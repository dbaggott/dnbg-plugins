#!/usr/bin/env bats
#
# lib-harness.sh with opencode's entries: identity, the session-state
# directory, tool names, the readers over a real store captured by
# fixtures/capture-opencode-store.sh, the call's shell process over the real
# `ps` lines fixtures/capture-opencode-ps.sh took, the hook adapter, and the
# payload with opencode's capability block.

bats_require_minimum_version 1.5.0
load live-hooks

ROOT="${BATS_TEST_DIRNAME}/.."
WORKFLOW="$ROOT/dnbg-workflow"
LIB="$WORKFLOW/scripts/lib-harness.sh"
FIXTURES="${BATS_TEST_DIRNAME}/fixtures"
# The captured store's session tree: a main session and one subagent.
MAIN=ses_d8fbfafa4ffeBE2L1xppNbaIBi
CHILD=ses_d8fbf94a7ffexmdtc5smOX0tfh

setup() {
  unset CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID CODEX_SESSION_ID ANTIGRAVITY_CONVERSATION_ID \
    DNBG_CALL_COMMAND DNBG_OPENCODE_VERSION CLAUDE_PLUGIN_ROOT
  # The library runs from this checkout, which no install prefix matches.
  export DNBG_HARNESS=opencode OPENCODE_SESSION_ID=$MAIN
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state" XDG_DATA_HOME="$BATS_TEST_TMPDIR/data"
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/config"
}

lib() {  # <shell code run after sourcing the library>
  run bash -c ". '$LIB'; $1"
}

store() {
  mkdir -p "$XDG_DATA_HOME/opencode"
  sqlite3 "$XDG_DATA_HOME/opencode/opencode.db" < "$FIXTURES/opencode/store.sql"
}

# --- identity -------------------------------------------------------------------

@test "the harness is opencode, with its session id and its own state directory" {
  lib 'echo "$HARNESS $(harness_session_id)"; harness_state_dir'
  [ "${lines[0]}" = "opencode $MAIN" ]
  [ "${lines[1]}" = "$XDG_STATE_HOME/dnbg-plugins/opencode/$MAIN" ]
}

@test "a dispatched agent's root session and claim id are its dispatcher's, from the store" {
  store
  OPENCODE_SESSION_ID=$CHILD lib 'harness_root_session_id; harness_claim_id'
  [ "$output" = "$MAIN"$'\n'"${MAIN: -8}" ]
  lib 'harness_root_session_id; harness_claim_id'
  [ "$output" = "$MAIN"$'\n'"${MAIN: -8}" ]
}

@test "without the store, the root is the session itself" {
  OPENCODE_SESSION_ID=$CHILD lib 'harness_root_session_id; harness_claim_id'
  [ "$output" = "$CHILD"$'\n'"${CHILD: -8}" ]
}

@test "opencode's tool names per capability, and no notification tool" {
  lib 'for c in shell file-edit question; do harness_tool $c; done; harness_tool notify || echo none'
  [ "$output" = $'shell\nedit|write|patch\nquestion\nnone' ]
}

@test "a hook input with a parent id is a dispatched agent's" {
  lib "harness_hook_dispatched '{\"session_id\":\"s\",\"parent_id\":\"p\"}'; harness_hook_dispatched '{\"session_id\":\"s\",\"parent_id\":\"\"}'"
  [ "$output" = $'1\n0' ]
}

@test "the client version is the wrapper's, else the opencode on PATH, and the floor is 2.5.1" {
  run env DNBG_OPENCODE_VERSION=2.6.0 bash -c ". '$LIB'; harness_client_version; harness_client_floor"
  [ "$output" = $'2.6.0\n2.5.1' ]
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/bin/sh\necho "opencode v2.4.9"\n' > "$BATS_TEST_TMPDIR/bin/opencode"
  chmod +x "$BATS_TEST_TMPDIR/bin/opencode"
  run env PATH="$BATS_TEST_TMPDIR/bin:$PATH" bash -c ". '$LIB'; harness_client_version"
  [ "$output" = 2.4.9 ]
}

@test "a start below the floor prints opencode's update notice" {
  run env DNBG_HARNESS=opencode DNBG_OPENCODE_VERSION=2.4.0 CLAUDE_PLUGIN_ROOT="$WORKFLOW" \
    "$WORKFLOW/hooks/setup-nudge.sh"
  [[ "$output" == *'dnbg needs opencode 2.5.1 or newer, and this is 2.4.0. Run `opencode upgrade` in a terminal.'* ]]
}

# --- context size and usage ----------------------------------------------------------

@test "the context size is the session's last assistant message's three input fields" {
  store
  lib 'harness_context_size'
  [ "$output" = "result=OK tokens=8566" ]
}

@test "a message still running its call, with no tokens yet, is passed over for the one before" {
  store
  sqlite3 "$XDG_DATA_HOME/opencode/opencode.db" \
    "insert into session_message values ('msg_zz', '$MAIN', 'assistant', 99, 0, 0, '{\"agent\":\"build\"}');"
  lib 'harness_context_size'
  [ "$output" = "result=OK tokens=8566" ]
}

@test "with an agent id, the size is that subagent's session's, through context-size.sh" {
  store
  run "$WORKFLOW/scripts/context-size.sh" --agent=$CHILD
  [ "$output" = "result=OK tokens=7426" ]
}

@test "an agent id is an opencode session id; anything else is a bad argument" {
  store
  run "$WORKFLOW/scripts/context-size.sh" --agent=a1b2c3
  [ "$status" -eq 2 ]
  [ "${lines[1]}" = "context-size.sh: an agent id is an opencode session id, ses_ then letters and digits: a1b2c3" ]
}

@test "no store, or a session with no assistant message, is unknown" {
  lib 'harness_context_size'
  [ "$output" = "result=UNKNOWN reason=no-transcript" ]
  store
  OPENCODE_SESSION_ID=ses_none lib 'harness_context_size'
  [ "$output" = "result=UNKNOWN reason=no-usage" ]
}

@test "a main session's usage totals it and its subagent, with a child line" {
  store
  run "$WORKFLOW/scripts/session-usage.sh" usage-0123456789abcdef
  [ "${lines[0]}" = "result=OK scope=session agent=main requests=7 input=14515 cache_write=0 cache_read=41472 output=1087" ]
  [ "${lines[1]}" = "child=spike-agent id=$CHILD depth=1 parent=session requests=2 input=7534 cache_write=0 cache_read=7168 output=156" ]
  [ "${#lines[@]}" -eq 2 ]
}

@test "a subagent's usage is its own session's" {
  store
  OPENCODE_SESSION_ID=$CHILD run "$WORKFLOW/scripts/session-usage.sh" usage-0123456789abcdef
  [ "$output" = "result=OK scope=self agent=spike-agent requests=2 input=7534 cache_write=0 cache_read=7168 output=156" ]
}

# --- the call's shell process ---------------------------------------------------------

# opencode's real `ps` lines: the exec'd call shell, then its pty parent.
opencode_ps() {  # <line> (1 the shell, 2 the pty)
  grep -v '^#' "$FIXTURES/harness/opencode-ps.txt" | sed -n "${1}p"
}

# A call shell as the fixture shows it, under a pty process as the fixture shows it.
opencode_shell() {  # <pid> <start>
  fake_ps_setup
  fake_shell "$1" "$2" "$(opencode_ps 1)"
  mkdir -p "$PS_TABLE/$FAKE_CLAUDE_PID"
  opencode_ps 2 > "$PS_TABLE/$FAKE_CLAUDE_PID/command"
}

# The command the capture ran, which the fixture's argv no longer quotes.
CAPTURED="/Users/someone/git/dnbg-plugins/.worktrees/opencode-port/tests/fixtures/capture-opencode-ps.sh 'a b' \"it's\""

@test "the call's shell is the pty daemon's child; its command is the wrapper's variable, quotes and all" {
  opencode_shell 6100 "Sun Dec 13 09:00:00 2026"
  run env FAKE_CALLER=6100 DNBG_CALL_COMMAND="$CAPTURED" bash -c \
    ". '$LIB'; harness_call_shell; printf '%s|%s|%s' \"\$CALL_PID\" \"\$CALL_START\" \"\${CALL_COMMANDS[0]}\""
  [ "$status" -eq 0 ]
  [ "$output" = "6100|SunDec130900002026|$CAPTURED" ]
}

@test "the hooks' record for the command passes the check, which claims it" {
  opencode_shell 6101 "Sun Dec 13 09:00:00 2026"
  bash -c '. "$1"; harness_record_call "$2" "$3"' _ "$LIB" "$MAIN" "$CAPTURED"
  run env FAKE_CALLER=6101 DNBG_CALL_COMMAND="$CAPTURED" bash -c ". '$LIB'; harness_hooks_live"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  run env FAKE_CALLER=6101 DNBG_CALL_COMMAND="$CAPTURED" bash -c ". '$LIB'; harness_hooks_live"
  [ "$status" -eq 0 ]
}

@test "without the wrapper's variable, the hooks did not run" {
  opencode_shell 6102 "Sun Dec 13 09:00:00 2026"
  bash -c '. "$1"; harness_record_call "$2" "$3"' _ "$LIB" "$MAIN" "$CAPTURED"
  run env FAKE_CALLER=6102 bash -c ". '$LIB'; harness_hooks_live"
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = hooks-not-live ]
}

@test "no opencode-pty ancestor is an unreadable command line, not the hooks fix" {
  opencode_shell 6103 "Sun Dec 13 09:00:00 2026"
  echo /usr/bin/something-else > "$PS_TABLE/$FAKE_CLAUDE_PID/command"
  echo 1 > "$PS_TABLE/$FAKE_CLAUDE_PID/ppid"
  run env FAKE_CALLER=6103 DNBG_CALL_COMMAND="$CAPTURED" bash -c ". '$LIB'; harness_hooks_live"
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = unreadable-command ]
  [[ "$output" == *"cannot read this harness's command line (opencode)"* ]]
}

# --- the adapter and the payload --------------------------------------------------

@test "the adapter denies with exit 2 and the reason on stderr, and allows with 0" {
  local repo="$BATS_TEST_TMPDIR/repo"
  git init -q "$repo"
  git -C "$repo" -c user.email=t@t -c user.name=t commit -q --allow-empty -m init
  echo x > "$repo/tracked.txt"
  git -C "$repo" add tracked.txt
  git -C "$repo" -c user.email=t@t -c user.name=t commit -qm tracked
  git -C "$repo" remote add origin git@github.com:acme-corp/repo.git
  local in
  in=$(jq -cn --arg f "$repo/tracked.txt" --arg c "$repo" \
    '{event:"pre-tool", tool:"edit", file:$f, cwd:$c, session_id:"ses_x", parent_id:""}')
  run --separate-stderr env DNBG_WORKFLOW_OWNERS=acme-corp "$WORKFLOW/hooks/adapters/opencode.sh" check check-worktree <<<"$in"
  [ "$status" -eq 2 ]
  [[ "$stderr" == *worktree* ]]
  in=$(jq -cn --arg c "$repo" '{event:"pre-tool", tool:"shell", command:"echo hi", cwd:$c, session_id:"ses_x"}')
  run env DNBG_WORKFLOW_OWNERS=acme-corp "$WORKFLOW/hooks/adapters/opencode.sh" check check-issue-create <<<"$in"
  [ "$status" -eq 0 ]
}

@test "the payload with opencode's capability block and every option set is under 24,000 bytes" {
  local out
  out=$(env -i PATH="$PATH" HOME="$BATS_TEST_TMPDIR/home" XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg" \
    DNBG_HARNESS=opencode CLAUDE_PLUGIN_ROOT="$WORKFLOW" \
    DNBG_WORKFLOW_OWNERS=a-long-owner-name,another-owner,a-third-owner \
    DNBG_WORKFLOW_WORKTREE_PATH=some/longer/worktree/root DNBG_WORKFLOW_CLAIM_LABEL=assigned:a-longer-claim-label \
    DNBG_WORKFLOW_DATA_DIR=/some/long/data/dir DNBG_WORKFLOW_RETROSPECTIVE_DIR=/some/long/retro/dir \
    DNBG_WORKFLOW_FINDINGS_DIR=/some/long/findings/dir DNBG_WORKFLOW_RETROSPECTIVES=true \
    DNBG_WORKFLOW_VERSION_STAMP=true DNBG_WORKFLOW_AUTO_RUN_SPEC_REVIEWS=true \
    DNBG_WORKFLOW_AUTO_START_PR_REVIEWER=true DNBG_WORKFLOW_SETUP_NOTICE=false \
    DNBG_WORKFLOW_MAIN_SESSION_HANDOFF_SIZE=300000 DNBG_WORKFLOW_DISPATCHED_HANDOFF_SIZE=100000 \
    "$WORKFLOW/hooks/inject-rules.sh")
  [[ "$out" == *"## Capabilities on this harness: opencode"* ]]
  [[ "$out" != *"Capabilities on this harness: Claude Code"* ]]
  [[ "$out" == *"configuration overrides"* ]]
  [ "$(printf '%s' "$out" | wc -c)" -lt 24000 ]
}

@test "the committed opencode hook config matches the generated one, without the picker check" {
  run "$ROOT/scripts/dev/hook-emitters/opencode.sh" "$WORKFLOW/hooks/hook-list.json"
  [ "$output" = "$(cat "$ROOT/opencode/hooks.json")" ]
  [[ "$output" != *check-picker-notify* ]]
}
