#!/usr/bin/env bats
#
# Codex's port: its hook adapter, which parses an apply_patch edit's files, its
# lib-harness.sh entries, the hook-trust and sandbox checks, its hook config and
# its manifests. The hook inputs, the call fixture, the rollouts and the
# hooks/list answer are what Codex 0.177.3 produced in live runs, and the turn
# and session-start inputs what 0.177.4 did, with their paths shortened.

bats_require_minimum_version 1.5.0

ROOT="${BATS_TEST_DIRNAME}/.."
WORKFLOW="$ROOT/dnbg-workflow"
HOOKS="$WORKFLOW/hooks"
LIB="$WORKFLOW/scripts/lib-harness.sh"
FIXTURES="${BATS_TEST_DIRNAME}/fixtures"
ROOTID=01a270b3-b388-7f71-9afe-c774744d044f
CHILD=01a270b3-d78f-7d62-acb9-394fb25c1cff

setup() {
  TMP="$(mktemp -d)"
  export XDG_CONFIG_HOME="$TMP/xdg" XDG_STATE_HOME="$TMP/state" CLAUDE_CONFIG_DIR="$TMP/claude"
  export CODEX_HOME="$TMP/codex"
  # This checkout is no Codex install, so the harness is named.
  export DNBG_WORKFLOW_OWNERS=acme-corp DNBG_HARNESS=codex
  unset CLAUDE_CODE_SESSION_ID CLAUDE_PLUGIN_ROOT OPENCODE_SESSION_ID CODEX_SANDBOX CODEX_VERSION
  unset CODEX_THREAD_ID CODEX_SESSION_ID CODEX_TOOL_CALL_ID ANTIGRAVITY_CONVERSATION_ID
  REPO="$TMP/repo"
  mkdir -p "$REPO"
  git -C "$REPO" init -q
  git -C "$REPO" config user.email t@t
  git -C "$REPO" config user.name t
  echo tracked > "$REPO/tracked.txt"
  git -C "$REPO" add tracked.txt
  git -C "$REPO" commit -qm init
  git -C "$REPO" remote add origin git@github.com:acme-corp/repo.git
  stub_codex "$FIXTURES/codex/hooks-list.json"
}

teardown() { rm -rf "$TMP"; }

# A `codex` on PATH whose app server answers initialize, then hooks/list with
# <hooks-list> and config/batchWrite with ok, each after a notification as the
# real one sends; it logs each request it is sent to $TMP/requests.
stub_codex() {  # <hooks-list-result>
  mkdir -p "$TMP/bin"
  cp "$1" "$TMP/hooks-list.json"
  cat > "$TMP/bin/codex" <<EOF
#!/usr/bin/env bash
[ "\$1" = app-server ] || { echo "codex-cli 0.177.3"; exit 0; }
while IFS= read -r line; do
  printf '%s\n' "\$line" >> "$TMP/requests"
  id=\$(jq -r '.id // empty' <<<"\$line"); [ -n "\$id" ] || continue
  echo '{"method":"remoteControl/status/changed","params":{}}'
  case \$(jq -r .method <<<"\$line") in
    hooks/list) jq -c --argjson id "\$id" '{id: \$id, result: .}' "$TMP/hooks-list.json" ;;
    config/batchWrite) echo "{\"id\":\$id,\"result\":{\"status\":\"ok\"}}" ;;
    *) echo "{\"id\":\$id,\"result\":{}}" ;;
  esac
done
EOF
  chmod +x "$TMP/bin/codex"
  export PATH="$TMP/bin:$PATH"
}

# The hooks/list fixture with the hook <key> in <status>.
hook_status() {  # <key-suffix> <trustStatus>
  jq -c --arg k "$1" --arg s "$2" \
    '.data[0].hooks |= map(if (.key | endswith($k)) then .trustStatus = $s else . end)' \
    "$FIXTURES/codex/hooks-list.json" > "$TMP/hooks-list.json"
}

# A PreToolUse input as Codex sends it, from the live fixtures.
apply_patch_input() {  # <patch>
  jq -c --arg p "$1" --arg cwd "$REPO" '.tool_input.command = $p | .cwd = $cwd' "$FIXTURES/codex/hook-apply-patch.json"
}
bash_input() {  # <command> [tool-use-id]
  jq -c --arg c "$1" --arg id "${2:-exec-1}" --arg cwd "$REPO" \
    '.hook | .tool_input.command = $c | .tool_use_id = $id | .cwd = $cwd' "$FIXTURES/harness/codex-call.json"
}

adapter() {  # <adapter> <args…> < input
  local adapter=$1; shift
  "$adapter" "$@" > "$TMP/out" 2> "$TMP/err" && status=0 || status=$?
  output=$(cat "$TMP/out")
}

# --- the adapter ------------------------------------------------------------------

@test "an apply_patch on a tracked file in the main checkout denies with exit 2, the reason on stderr" {
  apply_patch_input $'*** Begin Patch\n*** Update File: tracked.txt\n@@\n-tracked\n+changed\n*** End Patch' > "$TMP/in"
  adapter "$HOOKS/adapters/codex.sh" check check-worktree < "$TMP/in"
  [ "$status" -eq 2 ] && [ -z "$output" ]
  [[ "$(cat "$TMP/err")" == "BLOCKED by dnbg-workflow:check-worktree"* ]]
}

@test "a patch is checked file by file: one blocked file among new ones blocks it" {
  apply_patch_input $'*** Begin Patch\n*** Add File: new.txt\n+hi\n*** Update File: tracked.txt\n*** Move to: moved.txt\n*** End Patch' > "$TMP/in"
  adapter "$HOOKS/adapters/codex.sh" check check-worktree < "$TMP/in"
  [ "$status" -eq 2 ]
  apply_patch_input $'*** Begin Patch\n*** Add File: new.txt\n+hi\n*** Add File: '"$TMP"$'/elsewhere.txt\n+x\n*** End Patch' > "$TMP/in"
  adapter "$HOOKS/adapters/codex.sh" check check-worktree < "$TMP/in"
  [ "$status" -eq 0 ] && [ -z "$(cat "$TMP/err")" ]
}

@test "Codex's real apply_patch input, a new untracked file, is allowed" {
  jq -c --arg cwd "$REPO" '.cwd = $cwd' "$FIXTURES/codex/hook-apply-patch.json" > "$TMP/in"
  adapter "$HOOKS/adapters/codex.sh" check check-worktree < "$TMP/in"
  [ "$status" -eq 0 ]
}

@test "a shell call reaches its checks, and a deny is exit 2 with the reason on stderr" {
  bash_input 'gh issue create --repo acme-corp/repo --title x' > "$TMP/in"
  adapter "$HOOKS/adapters/codex.sh" check check-issue-create < "$TMP/in"
  [ "$status" -eq 2 ]
  [[ "$(cat "$TMP/err")" == "BLOCKED by dnbg-workflow:check-issue-create"* ]]
  bash_input 'ls' > "$TMP/in"
  adapter "$HOOKS/adapters/codex.sh" check check-issue-create < "$TMP/in"
  [ "$status" -eq 0 ]
}

@test "the shell hook records one run, under the call's id rather than its command" {
  bash_input 'GH_TOKEN=secret gh api /user' exec-abc > "$TMP/in"
  adapter "$HOOKS/adapters/codex.sh" check record-call < "$TMP/in"
  [ "$status" -eq 0 ]
  local dir="$TMP/state/dnbg-plugins/codex/$(jq -r .env.CODEX_SESSION_ID "$FIXTURES/harness/codex-call.json")"
  [ -e "$dir/hooks/record-call" ]
  local key
  key=$(bash -c '. "$1"; harness_command_key exec-abc' _ "$LIB")
  [ "$(find "$dir/calls/$key" -name 'run.*' | wc -l | tr -d ' ')" -eq 1 ]
  ! grep -rq secret "$TMP/state"
}

@test "a dispatched agent's hook is marked dispatched and records under the root's session" {
  mkdir -p "$TMP/plugin/hooks/checks" "$TMP/plugin/hooks/adapters"
  cp "$HOOKS/adapters/codex.sh" "$TMP/plugin/hooks/adapters/"
  ln -s "$WORKFLOW/scripts" "$TMP/plugin/scripts"
  printf '#!/usr/bin/env bash\necho "$DNBG_HOOK_DISPATCHED $DNBG_HOOK_SESSION"; exit 10\n' > "$TMP/plugin/hooks/checks/who.sh"
  chmod +x "$TMP/plugin/hooks/checks/who.sh"
  adapter "$TMP/plugin/hooks/adapters/codex.sh" check who < "$FIXTURES/codex/hook-agent-bash.json"
  [ "$(cat "$TMP/err")" = "1 $ROOTID" ]
}

@test "a copy that does not read as Codex's denies every check, and its rules' entry says why" {
  unset DNBG_HARNESS
  bash_input ls > "$TMP/in"
  adapter "$HOOKS/adapters/codex.sh" check check-issue-create < "$TMP/in"
  [ "$status" -eq 2 ]
  [[ "$(cat "$TMP/err")" == "dnbg-workflow at $(cd "$WORKFLOW" && pwd -P) is not where Codex installs plugins"*"DNBG_HARNESS=codex." ]]
  adapter "$HOOKS/adapters/codex.sh" run inject-rules.sh < /dev/null
  [ "$status" -eq 0 ]
  [[ "$output" == "## dnbg-workflow: enforcement is INACTIVE (this copy is not Codex's install)"* ]]
  adapter "$HOOKS/adapters/codex.sh" run inject-rules-subagent.sh < /dev/null
  [[ "$output" == "## dnbg-workflow: enforcement is INACTIVE (this copy is not Codex's install)"* ]]
}

@test "a copy that does not read as Codex's lets every turn and session-start check through" {
  unset DNBG_HARNESS
  local f
  for f in hook-prompt hook-stop hook-session-start; do
    adapter "$HOOKS/adapters/codex.sh" check write-crook-label < "$FIXTURES/codex/$f.json"
    [ "$status" -eq 0 ] && [ -z "$output" ] && [ -z "$(cat "$TMP/err")" ]
  done
}

# --- the crook contract --------------------------------------------------------------
#
# A fake `hc` stands in for Herdr, as in hooks.bats: `ls` lists t2 and t3,
# HC_TERMINAL_ID naming t2, and `get` prints t3 with $HC_CROOK as its
# `crook` label when set and the process group of this test's shell, which
# runs the adapter, as its foreground pid, or $HC_PID when set; t2 has pid 1.
# Pid 4242 in $HC_CROOK stands for that pid. `label` records its terminal and
# value in $TMP/label. A label is compared on the fields these cases check, so
# one the writer adds does not break them.

crook_hook() {  # <hook-input-file>
  mkdir -p "$TMP/hc-bin"
  cat > "$TMP/hc-bin/hc" <<'HC'
#!/usr/bin/env bash
case "$1" in
  ls) jq -cn '{terminals: [{address: "t2"}, {address: "t3"}]}' ;;
  get)
    if [ "$4" = t3 ]; then pid=${HC_PID-$HC_GROUP}; ask=${HC_CROOK//\"pid\":4242/\"pid\":$HC_GROUP}
    else pid=1; ask=; fi
    jq -cn --arg a "$4" --arg ask "$ask" --argjson pid "$pid" \
      '{address: $a, labels: (if $ask == "" then {} else {"crook": $ask} end), foreground: {pid: $pid}}' ;;
  label) printf '%s %s' "$4" "$5" > "$HC_LABEL" ;;
esac
HC
  chmod +x "$TMP/hc-bin/hc"
  rm -f "$TMP/label"
  HC_TERMINAL_ID=t2 HC_GROUP="$(ps -o pgid= -p "$BASHPID" | tr -d ' ')" HC_LABEL="$TMP/label" HC_CROOK="${HC_CROOK-}" PATH="$TMP/hc-bin:$PATH" \
    adapter "$HOOKS/adapters/codex.sh" check write-crook-label < "$1"
}

written_label() {
  [ -e "$TMP/label" ] && cut -d' ' -f2- "$TMP/label" | cut -d= -f2- | jq -c '{version, writer, turn, ended, asks}'
}

@test "Codex's turn start writes turn N+1, not ended, with no asks" {
  HC_CROOK='{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":4,"ended":true,"asks":[]}' \
    crook_hook "$FIXTURES/codex/hook-prompt.json"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -z "$(cat "$TMP/err")" ]
  [ "$(written_label)" = '{"version":4,"writer":"dnbg","turn":5,"ended":false,"asks":[]}' ]
}

@test "Codex's turn end writes its final message's asks, ended, for the turn that started" {
  HC_CROOK='{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":5,"ended":false,"asks":[]}' \
    crook_hook "$FIXTURES/codex/hook-stop.json"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ -z "$(cat "$TMP/err")" ]
  [ "$(written_label)" = '{"version":4,"writer":"dnbg","turn":5,"ended":true,"asks":[{"kind":"question","text":"answer whether to continue?"}]}' ]
}

@test "Codex's turn end labels the terminal whose foreground group ran the hook, with its pid" {
  crook_hook "$FIXTURES/codex/hook-stop.json"
  [ "$status" -eq 0 ] && [ "$(cut -d' ' -f1 "$TMP/label")" = t3 ]
  [ "$(cut -d= -f2- "$TMP/label" | jq .pid)" = "$(ps -o pgid= -p "$BASHPID" | tr -d ' ')" ]
}

@test "a hook run by Codex's shared daemon, in no terminal's foreground group, writes nothing" {
  local in
  for in in hook-prompt hook-stop hook-session-start; do
    HC_PID=31337 crook_hook "$FIXTURES/codex/$in.json"
    [ "$status" -eq 0 ] && [ -z "$output" ] && [ ! -e "$TMP/label" ]
  done
}

@test "a turn that ends on Codex's question tool, with no final message, leaves the turn started" {
  local stop
  for stop in 'del(.last_assistant_message)' '.last_assistant_message = null' '.last_assistant_message = ""'; do
    jq -c "$stop" "$FIXTURES/codex/hook-stop.json" > "$TMP/in"
    HC_CROOK='{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":5,"ended":false,"asks":[]}' crook_hook "$TMP/in"
    [ "$status" -eq 0 ] && [ ! -e "$TMP/label" ]
  done
}

@test "Codex's session start writes an ended turn for a new or cleared session and for no other source" {
  local source
  for source in startup clear; do
    jq -c --arg s "$source" '.source = $s' "$FIXTURES/codex/hook-session-start.json" > "$TMP/in"
    HC_CROOK='{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":5,"ended":false,"asks":[]}' crook_hook "$TMP/in"
    [ "$status" -eq 0 ] && [ -z "$output" ]
    [ "$(written_label)" = '{"version":4,"writer":"dnbg","turn":6,"ended":true,"asks":[]}' ]
  done
  for source in resume compact fork; do
    jq -c --arg s "$source" '.source = $s' "$FIXTURES/codex/hook-session-start.json" > "$TMP/in"
    crook_hook "$TMP/in"
    [ "$status" -eq 0 ] && [ ! -e "$TMP/label" ]
  done
}

@test "Codex's hook config runs the crook writer at turn start, turn end, and a startup or clear session start" {
  local writer='"${PLUGIN_ROOT}"/hooks/adapters/codex.sh check write-crook-label'
  [ "$(jq -c --arg w "$writer" '[.hooks.SessionStart[] | select(any(.hooks[]; .command == $w)) | .matcher]' \
    "$HOOKS/codex-hooks.json")" = '["startup","clear"]' ]
  [ "$(jq -c --arg w "$writer" '[.hooks.UserPromptSubmit[], .hooks.Stop[] | {matcher, commands: [.hooks[].command]}
       | select(.commands == [$w] and .matcher == null)] | length' "$HOOKS/codex-hooks.json")" = 2 ]
}

# --- the rules ---------------------------------------------------------------------

@test "the session-start hooks raise additionalContextLimit to at least 10,000 tokens" {
  run jq -r '.hooks.SessionStart[].hooks[], .hooks.SubagentStart[].hooks[] | .additionalContextLimit' \
    "$HOOKS/codex-hooks.json"
  [ "$status" -eq 0 ] && [ -n "$output" ]
  while IFS= read -r limit; do [ "$limit" -ge 10000 ]; done <<<"$output"
}

@test "the payload with Codex's capability block and every option set is under 24,000 bytes" {
  mkdir -p "$TMP/home"
  local payload
  payload=$(env -i PATH="$PATH" HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" DNBG_HARNESS=codex \
    CLAUDE_PLUGIN_ROOT="$WORKFLOW" DNBG_WORKFLOW_OWNERS=a-long-owner-name,another-owner,a-third-owner \
    DNBG_WORKFLOW_WORKTREE_PATH=some/longer/worktree/root DNBG_WORKFLOW_CLAIM_LABEL=assigned:a-longer-claim-label \
    DNBG_WORKFLOW_DATA_DIR=/some/long/data/dir DNBG_WORKFLOW_RETROSPECTIVE_DIR=/some/long/retro/dir \
    DNBG_WORKFLOW_FINDINGS_DIR=/some/long/findings/dir DNBG_WORKFLOW_RETROSPECTIVES=true \
    DNBG_WORKFLOW_VERSION_STAMP=true DNBG_WORKFLOW_AUTO_RUN_SPEC_REVIEWS=true \
    DNBG_WORKFLOW_AUTO_START_PR_REVIEWER=true DNBG_WORKFLOW_SETUP_NOTICE=false \
    DNBG_WORKFLOW_MAIN_SESSION_HANDOFF_SIZE=300000 DNBG_WORKFLOW_DISPATCHED_HANDOFF_SIZE=100000 \
    "$HOOKS/inject-rules.sh")
  [[ "$payload" == *"$(cat "$WORKFLOW/capabilities/codex.md")"* ]]
  echo "bytes=$(printf '%s' "$payload" | wc -c)"
  [ "$(printf '%s' "$payload" | wc -c)" -lt 24000 ]
}

@test "the rules reach a dispatched agent through the adapter, with Codex's capability block" {
  jq -cn --arg s "$ROOTID" --arg a "$CHILD" \
    '{session_id: $s, hook_event_name: "SubagentStart", agent_id: $a, agent_type: "default"}' > "$TMP/in"
  CLAUDE_PLUGIN_ROOT="$WORKFLOW" adapter "$HOOKS/adapters/codex.sh" run inject-rules-subagent.sh < "$TMP/in"
  [ "$status" -eq 0 ]
  [[ "$(jq -r .hookSpecificOutput.additionalContext <<<"$output")" == *"## Capabilities on this harness: OpenAI Codex CLI"* ]]
  [ -e "$TMP/state/dnbg-plugins/codex/$ROOTID/hooks/inject-rules-subagent" ]
}

# --- lib-harness.sh's Codex entries ---------------------------------------------------

codex_lib() {  # <shell code run after sourcing the library>
  run env CODEX_SESSION_ID="${SESSION-$ROOTID}" CODEX_THREAD_ID="${THREAD-$ROOTID}" bash -c ". '$LIB'; $1"
}

rollouts() {
  mkdir -p "$CODEX_HOME/sessions/2026/12/13"
  cp "$FIXTURES/codex/rollout-main.jsonl" "$CODEX_HOME/sessions/2026/12/13/rollout-2026-12-13T10-39-14-$ROOTID.jsonl"
  cp "$FIXTURES/codex/rollout-agent.jsonl" "$CODEX_HOME/sessions/2026/12/13/rollout-2026-12-13T10-39-24-$CHILD.jsonl"
}

@test "Codex's session id is the root's, main or dispatched, and so is its state directory" {
  codex_lib 'echo "$HARNESS $(harness_session_id) $(harness_root_session_id) $(harness_state_dir)"'
  [ "$output" = "codex $ROOTID $ROOTID $TMP/state/dnbg-plugins/codex/$ROOTID" ]
  THREAD=$CHILD codex_lib 'echo "$(harness_session_id) $(harness_state_dir)"'
  [ "$output" = "$ROOTID $TMP/state/dnbg-plugins/codex/$ROOTID" ]
}

@test "the claim id is the root id's random tail, so sessions started together do not share it" {
  THREAD=$CHILD codex_lib harness_claim_id
  [ "$output" = 744d044f ]
  # Two ids from one minute, sharing their first eight digits.
  [ "${CHILD:0:8}" = "${ROOTID:0:8}" ]
  SESSION=$CHILD codex_lib harness_claim_id
  [ "$output" = "${CHILD: -8}" ]
  [ "$output" != 744d044f ]
}

@test "Codex's tool names, with no notify tool" {
  codex_lib 'for c in shell file-edit question; do harness_tool $c; done; harness_tool notify || echo none'
  [ "$output" = $'Bash\napply_patch\nrequest_user_input|request_user_input_async\nnone' ]
}

@test "a hook input with an agent_id is a dispatched agent's" {
  codex_lib "harness_hook_dispatched '$(cat "$FIXTURES/codex/hook-agent-bash.json")'; harness_hook_dispatched '$(cat "$FIXTURES/codex/hook-apply-patch.json")'"
  [ "$output" = $'1\n0' ]
}

@test "the context size is the last request's input tokens, the thread's or a task path's" {
  rollouts
  codex_lib harness_context_size
  [ "$output" = "result=OK tokens=$(jq -s '[.[] | select(.payload.type == "token_count")][-1].payload.info.last_token_usage.input_tokens' "$FIXTURES/codex/rollout-main.jsonl")" ]
  codex_lib 'harness_context_size /root/echo_sub'
  [ "$output" = "result=OK tokens=18129" ]
  codex_lib 'harness_context_size /root/nobody'
  [ "$output" = "result=UNKNOWN reason=no-transcript" ]
  THREAD= codex_lib harness_context_size
  [ "$output" = "result=UNKNOWN reason=no-session-id" ]
}

@test "a dispatched agent's size counts only its own requests, not the parent's it was forked with" {
  rollouts
  local f="$CODEX_HOME/sessions/2026/12/13/rollout-2026-12-13T10-39-24-$CHILD.jsonl"
  head -n 2 "$FIXTURES/codex/rollout-agent.jsonl" > "$f"
  echo '{"ordinal":5,"type":"event_msg","payload":{"type":"token_count","info":{"last_token_usage":{"input_tokens":999}}}}' >> "$f"
  codex_lib 'harness_context_size /root/echo_sub'
  [ "$output" = "result=UNKNOWN reason=no-usage" ]
}

@test "a task path is an agent id on Codex, and the handoff fires on its size" {
  rollouts
  codex_lib "'$WORKFLOW/scripts/ready-handoff.sh' --agent=/root/echo_sub --size=1000"
  [ "$output" = "result=OK next=SHEPHERD tokens=18129 size=1000" ]
  codex_lib "'$WORKFLOW/scripts/ready-handoff.sh' --agent=/root/echo_sub --size=200000"
  [ "$output" = "result=OK next=CARRY_ON tokens=18129 size=200000" ]
  codex_lib "'$WORKFLOW/scripts/context-size.sh' --agent=$CHILD"
  [ "$status" -eq 2 ]
  [[ "$output" == *"an agent id is a task path such as /root/<task_name>, as spawn_agent returns: $CHILD"* ]]
}

@test "usage counts the thread's own requests when its rollout holds the nonce" {
  rollouts
  local f
  for f in "$CODEX_HOME"/sessions/2026/12/13/*.jsonl; do echo '{"type":"response_item","payload":{"output":"usage-0123456789abcdef"}}' >> "$f"; done
  codex_lib 'harness_session_usage usage-0123456789abcdef'
  [[ "$output" == "result=OK scope=session agent=main requests=5 input="* ]]
  THREAD=$CHILD codex_lib 'harness_session_usage usage-0123456789abcdef'
  [ "$output" = "result=OK scope=self agent=dispatched requests=2 input=$(( 18077 + 18129 - $(jq -s '[.[] | select(.type == "token_usage_record") | .payload.usage.cached_input_tokens] | add' "$FIXTURES/codex/rollout-agent.jsonl") )) cache_write=0 cache_read=$(jq -s '[.[] | select(.type == "token_usage_record") | .payload.usage.cached_input_tokens] | add' "$FIXTURES/codex/rollout-agent.jsonl") output=$(jq -s '[.[] | select(.type == "token_usage_record") | .payload.usage.output_tokens] | add' "$FIXTURES/codex/rollout-agent.jsonl")" ]
  codex_lib 'harness_session_usage usage-ffffffffffffffff'
  [ "$output" = "result=UNKNOWN reason=no-match" ]
}

@test "the client version is CODEX_VERSION, and Codex's floor is the one docs/requirements.md states" {
  run env CODEX_VERSION=0.177.3 bash -c ". '$LIB'; harness_client_version"
  [ "$output" = 0.177.3 ]
  local doc script
  doc=$(sed -n 's/^| OpenAI Codex CLI | v\([0-9.]*[0-9]\) |$/\1/p' "$ROOT/docs/requirements.md")
  script=$(sed -n 's/^CODEX_FLOOR=//p' "$WORKFLOW/scripts/harness/codex.sh")
  [ -n "$doc" ] && [ "$doc" = "$script" ]
}

# --- the liveness check on Codex ------------------------------------------------------

record() {  # <command> <tool-use-id>
  bash_input "$1" "$2" | "$HOOKS/adapters/codex.sh" check record-call
}

check_in() {  # <tool-call-id> [extra env…]
  local id=$1; shift
  run env CODEX_SESSION_ID="$(jq -r .env.CODEX_SESSION_ID "$FIXTURES/harness/codex-call.json")" \
    CODEX_TOOL_CALL_ID="$id" "$@" bash -c ". '$LIB'; harness_hooks_live"
}

@test "Codex's real call is claimed by the id its hook was given" {
  jq -c .hook "$FIXTURES/harness/codex-call.json" | "$HOOKS/adapters/codex.sh" check record-call
  run env CODEX_SESSION_ID="$(jq -r .env.CODEX_SESSION_ID "$FIXTURES/harness/codex-call.json")" \
    CODEX_TOOL_CALL_ID="$(jq -r .env.CODEX_TOOL_CALL_ID "$FIXTURES/harness/codex-call.json")" \
    bash -c ". '$LIB'; harness_call_shell; printf '%s|%s|%s' \"\$CALL_PID\" \"\$CALL_START\" \"\${CALL_COMMANDS[0]}\"; harness_hooks_live"
  [ "$status" -eq 0 ]
  [ "$output" = "$(jq -r '.hook | "\(.tool_use_id)|codex|\(.tool_use_id)"' "$FIXTURES/harness/codex-call.json")" ]
}

@test "passes once the hook recorded the call, and again in the same call" {
  record 'gh issue list' exec-a
  check_in exec-a
  [ "$status" -eq 0 ] && [ -z "$output" ]
  check_in exec-a
  [ "$status" -eq 0 ]
}

@test "a call the hook never saw fails with the hooks fix" {
  record 'gh issue list' exec-a
  check_in exec-b
  [ "$status" -eq 1 ] && [ "${lines[0]}" = hooks-not-live ]
}

@test "a missing or malformed call id is an unreadable command line, not the hooks fix" {
  check_in ''
  [ "$status" -eq 1 ] && [ "${lines[0]}" = unreadable-command ]
  check_in 'bad/id'
  [ "$status" -eq 1 ] && [ "${lines[0]}" = unreadable-command ]
}

@test "a dnbg hook Codex no longer trusts fails the check with rerun setup, before the records" {
  record 'gh issue list' exec-a
  hook_status pre_tool_use:1:1 modified
  check_in exec-a
  [ "$status" -eq 1 ] && [ "${lines[0]}" = hooks-untrusted ]
  [[ "${lines[1]}" == *"Run the \`dnbg-workflow:setup\` skill again"* ]]
}

@test "a call in Codex's sandbox fails the check, naming danger-full-access" {
  record 'gh issue list' exec-a
  check_in exec-a CODEX_SANDBOX=seatbelt
  [ "$status" -eq 1 ] && [ "${lines[0]}" = codex-sandboxed ]
  [[ "${lines[1]}" == *"--sandbox danger-full-access"* ]]
}

@test "a dnbg hook turned off in Codex fails the check with its own fix, not rerun setup" {
  record 'gh issue list' exec-a
  jq -c '.data[0].hooks[1].enabled = false' "$FIXTURES/codex/hooks-list.json" > "$TMP/hooks-list.json"
  check_in exec-a
  [ "$status" -eq 1 ] && [ "${lines[0]}" = hooks-disabled ]
  [[ "${lines[1]}" == *'`/hooks`'* ]]
}

@test "only this install's dnbg-workflow hooks count, not another plugin named like dnbg's" {
  jq -c '.data[0].hooks += [.data[0].hooks[0] | .key = "dnbg-helpers@other:h" | .pluginId = "dnbg-helpers@other" | .trustStatus = "untrusted"]' \
    "$FIXTURES/codex/hooks-list.json" > "$TMP/hooks-list.json"
  run "$WORKFLOW/scripts/codex-config.sh" hooks
  [ "$output" = "result=OK untrusted=0 disabled=0 hooks=8" ]
  run "$WORKFLOW/scripts/codex-config.sh" trust
  [ "$output" = "result=OK trusted=0" ]
}

@test "with no answer from Codex's app server the check fails, saying so" {
  printf '#!/bin/sh\nexit 1\n' > "$TMP/bin/codex"
  record 'gh issue list' exec-a
  check_in exec-a
  [ "$status" -eq 1 ] && [ "${lines[0]}" = hooks-trust-unknown ]
}

# --- codex-config.sh and setup ----------------------------------------------------------

@test "codex-config.sh reports and grants trust through Codex's own config writer" {
  hook_status pre_tool_use:0:0 untrusted
  run "$WORKFLOW/scripts/codex-config.sh" hooks
  [ "$output" = "result=OK untrusted=1 disabled=0 hooks=8" ]
  run "$WORKFLOW/scripts/codex-config.sh" trust
  [ "$output" = "result=OK trusted=1" ]
  local edit key hash
  edit=$(jq -c 'select(.method == "config/batchWrite") | .params.edits[0]' "$TMP/requests")
  key=$(jq -r '.data[0].hooks[0].key' "$FIXTURES/codex/hooks-list.json")
  hash=$(jq -r '.data[0].hooks[0].currentHash' "$FIXTURES/codex/hooks-list.json")
  [ "$(jq -c --arg k "$key" '[.keyPath, .mergeStrategy, (.value | keys), .value[$k].trusted_hash, .value[$k].trusted_content_hash]' <<<"$edit")" = \
    "$(jq -nc --arg k "$key" --arg d "${hash%%/*}" --arg c "${hash#*/}" '["hooks.state", "upsert", [$k], $d, $c]')" ]
}

@test "codex-config.sh sandbox writes danger-full-access, and refuses inside the sandbox" {
  run "$WORKFLOW/scripts/codex-config.sh" sandbox
  [ "$output" = result=OK ]
  [ "$(jq -c 'select(.method == "config/batchWrite") | .params.edits' "$TMP/requests")" = \
    '[{"keyPath":"sandbox_mode","value":"danger-full-access","mergeStrategy":"replace"}]' ]
  run env CODEX_SANDBOX=seatbelt "$WORKFLOW/scripts/codex-config.sh" hooks
  [ "$output" = "result=ERROR reason=sandboxed" ]
  run "$WORKFLOW/scripts/codex-config.sh" hooks extra
  [ "$output" = "result=ERROR reason=bad-args" ]
}

@test "setup-check opens Codex's sandbox and trust checks" {
  run "$WORKFLOW/scripts/setup-check.sh"
  [[ "$output" == *$'\ncheck=codex-sandbox state=ok\ncheck=codex-trust state=ok untrusted=0 disabled=0 hooks=8\n'* ]]
  hook_status session_start:0:0 modified
  run "$WORKFLOW/scripts/setup-check.sh"
  [[ "$output" == *$'\ncheck=codex-trust state=open untrusted=1 disabled=0 hooks=8\n'* ]]
  [[ "${lines[-1]}" == "result=OK setup=incomplete open="*codex-trust* ]]
  run env CODEX_SANDBOX=seatbelt "$WORKFLOW/scripts/setup-check.sh"
  [[ "$output" == *$'\ncheck=codex-sandbox state=open sandbox=seatbelt\ncheck=codex-trust state=unknown\n'* ]]
  [[ "${lines[-1]}" == *codex-sandbox* ]]
}

# --- the install, the hook config and the manifests --------------------------------------

install_at() {  # <dir>
  mkdir -p "$1"
  cp -R "$WORKFLOW/scripts" "$1/scripts"
  echo "$1/scripts/lib-harness.sh"
}

@test "a copy in Codex's plugin cache is Codex's, and one in Claude's cache Claude's" {
  unset DNBG_HARNESS
  local lib
  mkdir -p "$CODEX_HOME" "$CLAUDE_CONFIG_DIR"
  lib=$(install_at "$CODEX_HOME/plugins/cache/dnbg/dnbg-workflow/2026.12.44")
  run env CLAUDE_CODE_SESSION_ID=c bash -c ". '$lib'; echo \$HARNESS"
  [ "$output" = codex ]
  lib=$(install_at "$TMP/home/.codex/plugins/cache/dnbg/dnbg-workflow/2026.12.44")
  run env -u CODEX_HOME HOME="$TMP/elsewhere" bash -c ". '$lib'; echo \$HARNESS"
  [ "$output" = codex ]
  lib=$(install_at "$CLAUDE_CONFIG_DIR/plugins/cache/dnbg/dnbg-workflow/2026.12.44")
  run env CODEX_SESSION_ID=x bash -c ". '$lib'; echo \$HARNESS"
  [ "$output" = claude ]
  lib=$(install_at "$TMP/home/.claude/plugins/cache/dnbg/dnbg-workflow/2026.12.44")
  run env -u CLAUDE_CONFIG_DIR HOME="$TMP/elsewhere" CODEX_SESSION_ID=x bash -c ". '$lib'; echo \$HARNESS"
  [ "$output" = claude ]
}

# Claude's narrower patterns leave out a cache neither under CLAUDE_CONFIG_DIR
# nor under a .claude directory, which the old `*/plugins/cache/*/…` matched.
@test "a Claude cache no entry's pattern matches is still Claude's" {
  unset DNBG_HARNESS
  local lib
  lib=$(install_at "$TMP/moved-config/plugins/cache/dnbg/dnbg-workflow/2026.12.44")
  run env -u CLAUDE_CONFIG_DIR HOME="$TMP/elsewhere" CODEX_SESSION_ID=x bash -c ". '$lib'; echo \$HARNESS"
  [ "$output" = claude ]
}

@test "Codex's hook config runs every hook through Codex's adapter, without check-picker-notify" {
  run jq -r '.hooks[][] | .hooks[].command' "$HOOKS/codex-hooks.json"
  [ "$status" -eq 0 ]
  while IFS= read -r c; do [[ "$c" == '"${PLUGIN_ROOT}"/hooks/adapters/codex.sh '* ]]; done <<<"$output"
  [[ "$output" != *check-picker-notify* ]]
  run jq -r '.hooks.PreToolUse[].matcher' "$HOOKS/codex-hooks.json"
  [ "$output" = $'apply_patch\nBash' ]
  [ "$(jq -r .hooks "$WORKFLOW/.codex-plugin/plugin.json")" = ./hooks/codex-hooks.json ]
}

@test "Codex's marketplace lists the four plugins that ship, each manifest naming it as its Claude one does" {
  [ "$(jq -r '[.plugins[].name] | sort | join(" ")' "$ROOT/.agents/plugins/marketplace.json")" = \
    "dnbg-agent-summaries dnbg-practices dnbg-work-summary dnbg-workflow" ]
  local p
  for p in dnbg-workflow dnbg-practices dnbg-work-summary dnbg-agent-summaries; do
    [ "$(jq -S '{name, version, description}' "$ROOT/$p/.codex-plugin/plugin.json")" = \
      "$(jq -S '{name, version, description}' "$ROOT/$p/.claude-plugin/plugin.json")" ] \
      || { echo "$p/.codex-plugin/plugin.json differs from its Claude manifest"; false; }
  done
  [ ! -e "$ROOT/dnbg-comforts/.codex-plugin" ] && [ ! -e "$ROOT/dnbg-all/.codex-plugin" ]
}
