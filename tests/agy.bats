#!/usr/bin/env bats
#
# agy's port: its hook adapter, which blocks only through a JSON deny with exit
# 0, its lib-harness.sh entries, its hook config and its manifests. The hook
# inputs and the call metadata are the shapes agy 1.5.30 sent in a live run.

bats_require_minimum_version 1.5.0

ROOT="${BATS_TEST_DIRNAME}/.."
WORKFLOW="$ROOT/dnbg-workflow"
HOOKS="$WORKFLOW/hooks"
LIB="$WORKFLOW/scripts/lib-harness.sh"
FIXTURES="${BATS_TEST_DIRNAME}/fixtures"
CID=27f6c5b3-1503-4e25-8ed0-96f9a32ae80f
CHILD=0806fafe-fe57-46d5-bf44-e125c64a2a8c

setup() {
  TMP="$(mktemp -d)"
  export XDG_CONFIG_HOME="$TMP/xdg" XDG_STATE_HOME="$TMP/state" CLAUDE_CONFIG_DIR="$TMP/claude"
  # This checkout is no agy install, so the harness is named.
  export DNBG_WORKFLOW_OWNERS=acme-corp DNBG_HARNESS=agy
  unset CLAUDE_CODE_SESSION_ID CLAUDE_PLUGIN_ROOT CODEX_THREAD_ID CODEX_SESSION_ID OPENCODE_SESSION_ID
  unset ANTIGRAVITY_CONVERSATION_ID ANTIGRAVITY_ROOT_CONVERSATION_ID ANTIGRAVITY_SOURCE_METADATA
  REPO="$TMP/repo"
  mkdir -p "$REPO"
  git -C "$REPO" init -q
  git -C "$REPO" config user.email t@t
  git -C "$REPO" config user.name t
  echo tracked > "$REPO/tracked.txt"
  git -C "$REPO" add tracked.txt
  git -C "$REPO" commit -qm init
  git -C "$REPO" remote add origin git@github.com:acme-corp/repo.git
}

teardown() { rm -rf "$TMP"; }

# A PreToolUse input as agy sends it.
tool_input() {  # <tool> <args-json> [conversation] [root]
  jq -cn --arg t "$1" --argjson a "$2" --arg c "${3:-$CID}" --arg r "${4:-${3:-$CID}}" --arg cwd "$REPO" \
    '{hookEventName: "PreToolUse", conversationId: $c, rootConversationId: $r, cwd: $cwd,
      workspacePaths: [$cwd], toolCall: {id: "call_1", name: $t, args: $a}, stepIdx: 2}'
}

adapter() {  # <adapter> <args…> < input
  local adapter=$1; shift
  "$adapter" "$@" > "$TMP/out" 2> "$TMP/err" && status=0 || status=$?
  output=$(cat "$TMP/out")
}

# --- the adapter ------------------------------------------------------------------

@test "a deny is agy's JSON deny on stdout, with exit 0" {
  tool_input edit_file "$(jq -cn --arg p "$REPO/tracked.txt" '{Path: $p, Target: "a", Replacement: "b"}')" > "$TMP/in"
  adapter "$HOOKS/adapters/agy.sh" check check-worktree < "$TMP/in"
  [ "$status" -eq 0 ]
  [ "$(jq -r .decision <<<"$output")" = deny ]
  [[ "$(jq -r .reason <<<"$output")" == "BLOCKED by dnbg-workflow:check-worktree"* ]]
}

@test "a write_file and a shell call reach their checks with agy's argument names" {
  tool_input write_file "$(jq -cn --arg p "$REPO/tracked.txt" '{Path: $p, Content: "x"}')" > "$TMP/in"
  adapter "$HOOKS/adapters/agy.sh" check check-worktree < "$TMP/in"
  [ "$status" -eq 0 ] && [ "$(jq -r .decision <<<"$output")" = deny ]
  tool_input run_command '{"CommandLine": "gh issue create --title x", "WaitMsBeforeAsync": 5000}' > "$TMP/in"
  adapter "$HOOKS/adapters/agy.sh" check check-issue-create < "$TMP/in"
  [ "$status" -eq 0 ]
  [[ "$(jq -r .reason <<<"$output")" == "BLOCKED by dnbg-workflow:check-issue-create"* ]]
}

@test "an allow prints nothing and exits 0" {
  tool_input write_file "$(jq -cn --arg p "$TMP/elsewhere.txt" '{Path: $p, Content: "x"}')" > "$TMP/in"
  adapter "$HOOKS/adapters/agy.sh" check check-worktree < "$TMP/in"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  tool_input run_command '{"CommandLine": "ls"}' > "$TMP/in"
  adapter "$HOOKS/adapters/agy.sh" check check-issue-create < "$TMP/in"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

# A copy of the hooks with one extra check, sharing the real scripts.
with_check() {  # <name> <body>
  mkdir -p "$TMP/plugin/hooks/checks" "$TMP/plugin/hooks/adapters"
  cp "$HOOKS/adapters/agy.sh" "$TMP/plugin/hooks/adapters/"
  ln -s "$WORKFLOW/scripts" "$TMP/plugin/scripts"
  printf '#!/usr/bin/env bash\n%s\n' "$2" > "$TMP/plugin/hooks/checks/$1.sh"
  chmod +x "$TMP/plugin/hooks/checks/$1.sh"
}

@test "a check that fails is a deny that names it, never a non-zero exit" {
  with_check broken 'echo "half a reason"; echo "jq: error at line 3" >&2; exit 3'
  tool_input run_command '{"CommandLine": "ls"}' > "$TMP/in"
  adapter "$TMP/plugin/hooks/adapters/agy.sh" check broken < "$TMP/in"
  [ "$status" -eq 0 ]
  [ "$(jq -r .decision <<<"$output")" = deny ]
  [[ "$(jq -r .reason <<<"$output")" == "dnbg's broken check failed (exit 3), so this call is blocked"*"jq: error at line 3" ]]
}

@test "input agy did not send in its shape is a deny, never a non-zero exit" {
  adapter "$HOOKS/adapters/agy.sh" check check-worktree <<<'not json'
  [ "$status" -eq 0 ]
  [[ "$(jq -r .reason <<<"$output")" == *"could not read agy's hook input"* ]]
}

@test "a bad hook name or usage exits 0" {
  adapter "$HOOKS/adapters/agy.sh" check ../x < /dev/null
  [ "$status" -eq 0 ]
  adapter "$HOOKS/adapters/agy.sh" bogus < /dev/null
  [ "$status" -eq 0 ]
}

@test "the adapter records the hook, and the shell hook one run of the command" {
  tool_input run_command '{"CommandLine": "echo \"it'"'"'s\""}' > "$TMP/in"
  adapter "$HOOKS/adapters/agy.sh" check record-call < "$TMP/in"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ -e "$TMP/state/dnbg-plugins/agy/$CID/hooks/record-call" ]
  [ "$(find "$TMP/state/dnbg-plugins/agy/$CID/calls" -name 'run.*' | wc -l | tr -d ' ')" -eq 1 ]
}

session_input() {  # <conversation> <root>
  jq -cn --arg c "$1" --arg r "$2" '{hookEventName: "SessionStart", conversationId: $c, rootConversationId: $r}'
}

@test "a session-start script runs only in its kind of conversation" {
  with_check unused ':'
  printf '#!/usr/bin/env bash\necho ran\n' > "$TMP/plugin/hooks/hello.sh"
  chmod +x "$TMP/plugin/hooks/hello.sh"
  session_input "$CID" "$CID" > "$TMP/main"
  session_input "$CHILD" "$CID" > "$TMP/child"
  adapter "$TMP/plugin/hooks/adapters/agy.sh" run hello.sh main < "$TMP/main"
  [ "$status" -eq 0 ] && [ -n "$output" ]
  adapter "$TMP/plugin/hooks/adapters/agy.sh" run hello.sh main < "$TMP/child"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  adapter "$TMP/plugin/hooks/adapters/agy.sh" run hello.sh dispatched < "$TMP/child"
  [ "$status" -eq 0 ] && [ -n "$output" ]
  adapter "$TMP/plugin/hooks/adapters/agy.sh" run hello.sh dispatched < "$TMP/main"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "plain output is a system message the model reads; a systemMessage only the user sees" {
  with_check unused ':'
  printf '#!/usr/bin/env bash\nprintf "## Rule\\nDo it."\n' > "$TMP/plugin/hooks/plain.sh"
  printf '#!/usr/bin/env bash\necho %s\n' "'{\"systemMessage\":\"NOTICE: x\",\"hookSpecificOutput\":{\"hookEventName\":\"SessionStart\",\"additionalContext\":\"rules\"}}'" > "$TMP/plugin/hooks/both.sh"
  printf '#!/usr/bin/env bash\ntrue\n' > "$TMP/plugin/hooks/quiet.sh"
  chmod +x "$TMP/plugin/hooks/"*.sh
  session_input "$CID" "$CID" > "$TMP/main"
  adapter "$TMP/plugin/hooks/adapters/agy.sh" run plain.sh main < "$TMP/main"
  [ "$output" = '{"injectSteps":[{"systemMessage":{"systemMessage":"## Rule\nDo it."}}]}' ]
  adapter "$TMP/plugin/hooks/adapters/agy.sh" run both.sh main < "$TMP/main"
  [ "$output" = '{"injectSteps":[{"systemMessage":{"systemMessage":"rules"}},{"systemMessage":{"systemMessage":"","metadata":{"user_markdown":"NOTICE: x"}}}]}' ]
  adapter "$TMP/plugin/hooks/adapters/agy.sh" run quiet.sh main < "$TMP/main"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "the rules reach a main conversation and a dispatched one, with agy's capability block" {
  session_input "$CID" "$CID" > "$TMP/main"
  session_input "$CHILD" "$CID" > "$TMP/child"
  adapter "$HOOKS/adapters/agy.sh" run inject-rules.sh main < "$TMP/main"
  [[ "$(jq -r '.injectSteps[0].systemMessage.systemMessage' <<<"$output")" == *"$(cat "$WORKFLOW/capabilities/agy.md")"* ]]
  adapter "$HOOKS/adapters/agy.sh" run inject-rules-subagent.sh dispatched < "$TMP/child"
  [[ "$(jq -r '.injectSteps[0].systemMessage.systemMessage' <<<"$output")" == *"## Capabilities on this harness: Google Antigravity CLI (agy)"* ]]
}

@test "the payload with agy's capability block and every option set is under 24,000 bytes" {
  mkdir -p "$TMP/home"
  local payload
  payload=$(env -i PATH="$PATH" HOME="$TMP/home" XDG_CONFIG_HOME="$TMP/xdg" DNBG_HARNESS=agy \
    CLAUDE_PLUGIN_ROOT="$WORKFLOW" DNBG_WORKFLOW_OWNERS=a-long-owner-name,another-owner,a-third-owner \
    DNBG_WORKFLOW_WORKTREE_PATH=some/longer/worktree/root DNBG_WORKFLOW_CLAIM_LABEL=assigned:a-longer-claim-label \
    DNBG_WORKFLOW_DATA_DIR=/some/long/data/dir DNBG_WORKFLOW_RETROSPECTIVE_DIR=/some/long/retro/dir \
    DNBG_WORKFLOW_FINDINGS_DIR=/some/long/findings/dir DNBG_WORKFLOW_RETROSPECTIVES=true \
    DNBG_WORKFLOW_VERSION_STAMP=true DNBG_WORKFLOW_AUTO_RUN_SPEC_REVIEWS=true \
    DNBG_WORKFLOW_AUTO_START_PR_REVIEWER=true DNBG_WORKFLOW_SETUP_NOTICE=false \
    DNBG_WORKFLOW_MAIN_SESSION_HANDOFF_SIZE=300000 DNBG_WORKFLOW_DISPATCHED_HANDOFF_SIZE=100000 \
    "$HOOKS/inject-rules.sh")
  [[ "$payload" == *"## Capabilities on this harness: Google Antigravity CLI (agy)"* ]]
  echo "bytes=$(printf '%s' "$payload" | wc -c)"
  [ "$(printf '%s' "$payload" | wc -c)" -lt 24000 ]
}

# --- lib-harness.sh's agy entries ---------------------------------------------------

agy_lib() {  # <shell code run after sourcing the library>
  run env ANTIGRAVITY_CONVERSATION_ID="${CONV-$CID}" ANTIGRAVITY_ROOT_CONVERSATION_ID="${ROOTC-$CID}" \
    ANTIGRAVITY_APP_DATA_DIR="$TMP/agy" bash -c ". '$LIB'; $1"
}

@test "agy's session id, state directory and tool names" {
  agy_lib 'echo "$HARNESS $(harness_session_id) $(harness_state_dir)"'
  [ "$output" = "agy $CID $TMP/state/dnbg-plugins/agy/$CID" ]
  agy_lib 'for c in shell file-edit question; do harness_tool $c; done; harness_tool notify || echo none'
  [ "$output" = $'run_command\nwrite_file|edit_file\nask_question\nnone' ]
}

@test "a hook input whose root conversation differs is a dispatched agent's" {
  agy_lib "harness_hook_dispatched '$(session_input "$CHILD" "$CID")'; harness_hook_dispatched '$(session_input "$CID" "$CID")'"
  [ "$output" = $'1\n0' ]
}

transcript_at() {  # <conversation> <file>
  mkdir -p "$TMP/agy/brain/$1/.system_generated/logs"
  cp "$2" "$TMP/agy/brain/$1/.system_generated/logs/transcript_full.jsonl"
}

@test "the context size is the last model response's input and cache reads" {
  transcript_at "$CID" "$FIXTURES/agy/transcript_full.jsonl"
  agy_lib harness_context_size
  [ "$output" = "result=OK tokens=10237" ]
  transcript_at "$CHILD" "$FIXTURES/agy/transcript_full.jsonl"
  agy_lib "harness_context_size $CHILD"
  [ "$output" = "result=OK tokens=10237" ]
  CONV=nope agy_lib harness_context_size
  [ "$output" = "result=UNKNOWN reason=no-transcript" ]
  CONV= agy_lib harness_context_size
  [ "$output" = "result=UNKNOWN reason=no-session-id" ]
}

@test "a conversation id is an agent id on agy, and the handoff fires on its size" {
  transcript_at "$CHILD" "$FIXTURES/agy/transcript_full.jsonl"
  agy_lib "'$WORKFLOW/scripts/ready-handoff.sh' --agent=$CHILD --size=1000"
  [ "$output" = "result=OK next=SHEPHERD tokens=10237 size=1000" ]
  agy_lib "'$WORKFLOW/scripts/ready-handoff.sh' --agent=$CHILD --size=20000"
  [ "$output" = "result=OK next=CARRY_ON tokens=10237 size=20000" ]
  agy_lib "'$WORKFLOW/scripts/context-size.sh' --agent=a1b2c3"
  [ "$status" -eq 2 ] && [ "${lines[0]}" = "result=ERROR reason=bad-args" ]
  [[ "$output" == *"an agent id is a conversation id, a lowercase UUID: a1b2c3"* ]]
}

@test "usage counts the conversation's model responses when its transcript holds the nonce" {
  { cat "$FIXTURES/agy/transcript_full.jsonl"
    echo '{"step_index":4,"type":"GENERIC","content":"Command output:\nusage-0123456789abcdef\n"}'
  } > "$TMP/t.jsonl"
  transcript_at "$CID" "$TMP/t.jsonl"
  agy_lib 'harness_session_usage usage-0123456789abcdef'
  [ "$output" = "result=OK scope=session agent=main requests=2 input=12469 cache_write=0 cache_read=7717 output=235" ]
  transcript_at "$CHILD" "$TMP/t.jsonl"
  CONV=$CHILD agy_lib 'harness_session_usage usage-0123456789abcdef'
  [ "$output" = "result=OK scope=self agent=dispatched requests=2 input=12469 cache_write=0 cache_read=7717 output=235" ]
  agy_lib 'harness_session_usage usage-ffffffffffffffff'
  [ "$output" = "result=UNKNOWN reason=no-match" ]
}

# --- the liveness check on agy --------------------------------------------------------

# The metadata agy gives a command, for <command> under tool-call <id>.
metadata() {  # <command> [id] [step]
  jq -cn --arg c "$1" --arg id "${2:-call_1}" --argjson s "${3:-2}" \
    '{tool: {conversationId: "x", stepIndex: $s, toolCall: {id: $id, name: "run_command",
      argumentsJson: ({CommandLine: $c, WaitMsBeforeAsync: 5000} | tojson)}}}'
}

check_in() {  # <metadata>
  run env ANTIGRAVITY_CONVERSATION_ID="$CID" ANTIGRAVITY_SOURCE_METADATA="$1" bash -c ". '$LIB'; harness_hooks_live"
}

record() {  # <command>
  env ANTIGRAVITY_CONVERSATION_ID="$CID" bash -c '. "$1"; harness_record_call "$2" "$3"' _ "$LIB" "$CID" "$1"
}

@test "agy's real call metadata reads back the call and its command exactly" {
  run env ANTIGRAVITY_CONVERSATION_ID="$CID" ANTIGRAVITY_SOURCE_METADATA="$(cat "$FIXTURES/harness/agy-source-metadata.json")" \
    bash -c ". '$LIB'; harness_call_shell; printf '%s|%s|%s' \"\$CALL_PID\" \"\$CALL_START\" \"\${CALL_COMMANDS[0]}\""
  [ "$status" -eq 0 ]
  [ "$output" = 'call_1992737275289728927|2|env > envdump.txt; echo $$ $PPID; ps -o pid,ppid,command -p $$' ]
}

@test "passes once the hook recorded the command, quotes and newlines included, and again in the same call" {
  local cmd=$'echo "it\'s" \\\nls'
  record "$cmd"
  check_in "$(metadata "$cmd")"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  check_in "$(metadata "$cmd")"
  [ "$status" -eq 0 ]
}

@test "two identical commands each claim their own run, and a repeat without a hook run fails" {
  record 'gh issue list'
  record 'gh issue list'
  check_in "$(metadata 'gh issue list' call_a 2)"
  [ "$status" -eq 0 ]
  check_in "$(metadata 'gh issue list' call_b 4)"
  [ "$status" -eq 0 ]
  check_in "$(metadata 'gh issue list' call_c 6)"
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = hooks-not-live ]
}

@test "metadata that is missing or of another shape is an unreadable command line, not the hooks fix" {
  record ls
  check_in ''
  [ "$status" -eq 1 ] && [ "${lines[0]}" = unreadable-command ]
  check_in '{"tool":{"toolCall":{"id":"call_1"}}}'
  [ "$status" -eq 1 ] && [ "${lines[0]}" = unreadable-command ]
  check_in "$(metadata ls 'bad/id')"
  [ "$status" -eq 1 ] && [ "${lines[0]}" = unreadable-command ]
}

# --- the crook contract on agy --------------------------------------------------------
#
# A fake `hc` stands in for Herdr, as in hooks.bats: `ls` lists t2 and t3,
# HC_TERMINAL_ID naming t2, and `get` prints t3 with $HC_CROOK as its
# `crook` label when set and the process group of this test's shell, which
# runs the adapter, as its foreground pid, or $HC_PID when set; t2 has pid 1.
# Pid 4242 in $HC_CROOK stands for that pid. `label` records its terminal and
# value in $TMP/label. The label's fields are asserted one by one, since the
# writer owns its whole shape.

crook_hook() {  # <input-file>
  mkdir -p "$TMP/hc-bin"
  cat > "$TMP/hc-bin/hc" <<'HC'
#!/usr/bin/env bash
case "$1" in
  ls) jq -cn '{terminals: [{address: "t2"}, {address: "t3"}]}' ;;
  get)
    if [ "$4" = t3 ]; then pid=${HC_PID-$HC_GROUP}; ask=${HC_CROOK//\"pid\":4242/\"pid\":$HC_GROUP}
    else pid=1; ask=; fi
    jq -cn --arg ask "$ask" --argjson pid "$pid" \
      '{labels: (if $ask == "" then {} else {"crook": $ask} end), foreground: {pid: $pid}}' ;;
  label) printf '%s %s' "$4" "$5" > "$HC_LABEL" ;;
esac
HC
  chmod +x "$TMP/hc-bin/hc"
  rm -f "$TMP/label"
  HC_TERMINAL_ID=t2 HC_GROUP="$(ps -o pgid= -p "$BASHPID" | tr -d ' ')" HC_LABEL="$TMP/label" HC_CROOK="${HC_CROOK-}" PATH="$TMP/hc-bin:$PATH" \
    adapter "$HOOKS/adapters/agy.sh" check write-crook-label < "$1"
}

label_field() { cut -d= -f2- "$TMP/label" | jq -c "$1"; }

# A PreInvocation input as agy sends it, before model call <n> of the turn.
invocation_input() {  # <n> [conversation] [root]
  jq -cn --argjson n "$1" --arg c "${2:-$CID}" --arg r "${3:-${2:-$CID}}" \
    '{hookEventName: "PreInvocation", conversationId: $c, rootConversationId: $r,
      invocationNum: $n, initialNumSteps: 4}'
}

# A Stop input as agy sends it, its transcript ending on <last-step-json>.
stop_input() {  # <last-step-json> [conversation] [root]
  { cat "$FIXTURES/agy/transcript_full.jsonl"; printf '%s\n' "$1"; } > "$TMP/transcript.jsonl"
  jq -cn --arg t "$TMP/transcript.jsonl" --arg c "${2:-$CID}" --arg r "${3:-${2:-$CID}}" \
    '{hookEventName: "Stop", conversationId: $c, rootConversationId: $r, transcriptPath: $t,
      terminationReason: "NO_TOOL_CALL", executionNum: 0, continuationActive: false, fullyIdle: true}'
}

response() {  # <content>
  jq -cn --arg m "$1" '{step_index: 6, source: "MODEL", type: "PLANNER_RESPONSE", status: "DONE", content: $m}'
}

@test "a turn's first model call writes its start, and no later call writes anything" {
  invocation_input 0 > "$TMP/in"
  crook_hook "$TMP/in"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ "$(label_field '[.turn, .ended, .asks]')" = '[1,false,[]]' ]
  invocation_input 1 > "$TMP/in"
  crook_hook "$TMP/in"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ ! -e "$TMP/label" ]
}

@test "Stop writes the asks of the final response in the transcript, ended, for the turn that started" {
  stop_input "$(response $'Done.\n\n**Your move:** check https://github.com/acme-corp/repo/pull/2')" > "$TMP/in"
  HC_CROOK='{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":4,"ended":false,"asks":[]}' crook_hook "$TMP/in"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ "$(label_field '[.turn, .ended, (.asks | map([.kind, .subject]))]')" = \
    '[4,true,[["check","https://github.com/acme-corp/repo/pull/2"]]]' ]
}

@test "the label goes on the terminal whose foreground group ran the hook, and nowhere when none did" {
  invocation_input 0 > "$TMP/in"
  crook_hook "$TMP/in"
  [ "$(cut -d' ' -f1 "$TMP/label")" = t3 ] && [ "$(label_field .pid)" = "$(ps -o pgid= -p "$BASHPID" | tr -d ' ')" ]
  HC_PID=31337 crook_hook "$TMP/in"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ ! -e "$TMP/label" ]
}

@test "Stop writes nothing when the transcript does not end on a final response" {
  local last
  for last in '{"step_index":4,"source":"SYSTEM","type":"CHECKPOINT","content":"# Resuming from a compaction"}' \
              "$(response '')" \
              "$(response 'Let me run the tests.' | jq -c '.tool_calls = [{name: "run_command"}]')" \
              "$(response 'Half a rep' | jq -c '.status = "RUNNING"')" \
              '{"step_index":6,"source":"MODEL","type":"PLANNER_RES'; do
    stop_input "$last" > "$TMP/in"
    crook_hook "$TMP/in"
    [ "$status" -eq 0 ] && [ -z "$output" ]
    [ ! -e "$TMP/label" ]
  done
  jq -cn '{hookEventName: "Stop", conversationId: "c", transcriptPath: "/nonexistent"}' > "$TMP/in"
  crook_hook "$TMP/in"
  [ "$status" -eq 0 ] && [ -z "$output" ] && [ ! -e "$TMP/label" ]
}

@test "a dispatched agent's turns write nothing" {
  invocation_input 0 "$CHILD" "$CID" > "$TMP/in"
  crook_hook "$TMP/in"
  [ ! -e "$TMP/label" ]
  stop_input "$(response '**Your move:** answer me?')" "$CHILD" "$CID" > "$TMP/in"
  crook_hook "$TMP/in"
  [ ! -e "$TMP/label" ]
}

@test "a check that fails at a turn's start or end prints nothing, since agy reads no decision there" {
  with_check broken 'echo "half a reason"; exit 3'
  invocation_input 0 > "$TMP/in"
  adapter "$TMP/plugin/hooks/adapters/agy.sh" check broken < "$TMP/in"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  stop_input "$(response 'Done.')" > "$TMP/in"
  adapter "$TMP/plugin/hooks/adapters/agy.sh" check broken < "$TMP/in"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

# --- the hook config and the manifests --------------------------------------------------

@test "agy's hooks.json runs every hook through agy's adapter, without check-picker-notify" {
  run jq -r '.["dnbg-workflow"] | (.SessionStart[].command), (.PreToolUse[].hooks[].command),
    (.PreInvocation[].command), (.Stop[].command)' "$WORKFLOW/hooks.json"
  [ "$status" -eq 0 ]
  while IFS= read -r c; do [[ "$c" == './hooks/adapters/agy.sh '* ]]; done <<<"$output"
  [[ "$output" != *check-picker-notify* ]]
  run jq -r '.["dnbg-workflow"].PreToolUse[].matcher' "$WORKFLOW/hooks.json"
  [ "$output" = $'write_file|edit_file\nrun_command' ]
}

@test "each agy manifest names the plugin as its Claude manifest does" {
  local p
  for p in dnbg-workflow dnbg-practices dnbg-work-summary dnbg-agent-summaries; do
    [ "$(jq -S '{name, version, description, author, homepage, repository}' "$ROOT/$p/plugin.json")" = \
      "$(jq -S '{name, version, description, author, homepage, repository}' "$ROOT/$p/.claude-plugin/plugin.json")" ] \
      || { echo "$p/plugin.json differs from its Claude manifest"; false; }
  done
  [ ! -e "$ROOT/dnbg-comforts/plugin.json" ] && [ ! -e "$ROOT/dnbg-all/plugin.json" ]
}

@test "agy's floor in harness/agy.sh is the one docs/requirements.md states" {
  local doc script
  doc=$(sed -n 's/^| Google Antigravity CLI (`agy`) | v\([0-9.]*[0-9]\) |$/\1/p' "$ROOT/docs/requirements.md")
  script=$(sed -n 's/^AGY_FLOOR=//p' "$WORKFLOW/scripts/harness/agy.sh")
  [ -n "$doc" ] && [ "$doc" = "$script" ]
}

@test "below agy's floor, the session start tells the user to update agy" {
  mkdir -p "$TMP/bin"
  printf '#!/bin/sh\necho 1.5.29\n' > "$TMP/bin/agy"
  chmod +x "$TMP/bin/agy"
  session_input "$CID" "$CID" > "$TMP/main"
  PATH="$TMP/bin:$PATH" DNBG_WORKFLOW_OWNERS= adapter "$HOOKS/adapters/agy.sh" run setup-nudge.sh main < "$TMP/main"
  [ "$status" -eq 0 ]
  [ "$(jq -r '.injectSteps[0].systemMessage.metadata.user_markdown' <<<"$output")" = \
    "NOTICE: dnbg needs agy 1.5.30 or newer, and this is 1.5.29. Run \`agy update\` in a terminal, or \`brew upgrade --cask antigravity-cli\` where Homebrew installed it." ]
}

@test "without jq the rules' entry says enforcement is inactive, and every hook exits 0" {
  mkdir -p "$TMP/nojq"
  local b
  for b in bash cat dirname; do ln -s "$(command -v "$b")" "$TMP/nojq/$b"; done
  session_input "$CID" "$CID" > "$TMP/main"
  PATH="$TMP/nojq" adapter "$HOOKS/adapters/agy.sh" run inject-rules.sh main < "$TMP/main"
  [ "$status" -eq 0 ]
  [[ "$(jq -r '.injectSteps[0].systemMessage.systemMessage' <<<"$output")" == "## dnbg-workflow: enforcement is INACTIVE (\`jq\` is not installed)"* ]]
  PATH="$TMP/nojq" adapter "$HOOKS/adapters/agy.sh" run setup-nudge.sh main < "$TMP/main"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  tool_input write_file "$(jq -cn --arg p "$REPO/tracked.txt" '{Path: $p}')" > "$TMP/in"
  PATH="$TMP/nojq" adapter "$HOOKS/adapters/agy.sh" check check-worktree < "$TMP/in"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

# A copy outside agy's install paths reads as Claude's, whose tool names and
# identities would let every agy call through.
@test "a copy that does not read as agy's denies every check, and its rules' entry says why once" {
  unset DNBG_HARNESS
  tool_input write_file "$(jq -cn --arg p "$TMP/elsewhere.txt" '{Path: $p}')" > "$TMP/in"
  adapter "$HOOKS/adapters/agy.sh" check check-worktree < "$TMP/in"
  [ "$status" -eq 0 ]
  [ "$(jq -r .decision <<<"$output")" = deny ]
  local reason
  reason=$(jq -r .reason <<<"$output")
  [[ "$reason" == "dnbg-workflow at $(cd "$WORKFLOW" && pwd -P) is not where agy installs plugins"* ]]
  [[ "$reason" == *"agy plugin install"*"DNBG_HARNESS=agy"* ]]
  session_input "$CID" "$CID" > "$TMP/main"
  adapter "$HOOKS/adapters/agy.sh" run inject-rules.sh main < "$TMP/main"
  [ "$status" -eq 0 ]
  [[ "$(jq -r '.injectSteps[0].systemMessage.systemMessage' <<<"$output")" == "## dnbg-workflow: enforcement is INACTIVE (this copy is not agy's install)"* ]]
  adapter "$HOOKS/adapters/agy.sh" run inject-rules.sh dispatched < "$TMP/main"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  adapter "$HOOKS/adapters/agy.sh" run setup-nudge.sh main < "$TMP/main"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "a tool call with no name has no capability" {
  with_check capability 'echo "cap=$DNBG_HOOK_CAPABILITY"; exit 10'
  jq -cn '{hookEventName: "PreToolUse", conversationId: "c", toolCall: {args: {}}}' > "$TMP/in"
  adapter "$TMP/plugin/hooks/adapters/agy.sh" check capability < "$TMP/in"
  [ "$(jq -r .reason <<<"$output")" = "cap=" ]
}

@test "a half-written last transcript line is passed over" {
  { cat "$FIXTURES/agy/transcript_full.jsonl"; printf '{"step_index":4,"type":"PLANNER_RES'; } > "$TMP/t.jsonl"
  transcript_at "$CID" "$TMP/t.jsonl"
  agy_lib harness_context_size
  [ "$output" = "result=OK tokens=10237" ]
}

@test "a dispatched agent's claim id is its root conversation's, so it owns its dispatcher's claim" {
  CONV=$CHILD ROOTC=$CID agy_lib 'echo "$(harness_session_id) $(harness_root_session_id) $(harness_claim_id)"'
  [ "$output" = "$CHILD $CID ${CID:0:8}" ]
  agy_lib 'harness_claim_id'
  [ "$output" = "${CID:0:8}" ]
}
