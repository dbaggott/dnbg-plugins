#!/usr/bin/env bats
#
# lib-harness.sh with Claude Code's entries: identity, the session-state
# directory, tool names, the readers, and the hook liveness records and check.
# The liveness tests run against a fake process table (live-hooks.bash), each
# check as a process whose call shell the test picks.

load live-hooks

SCRIPTS="${BATS_TEST_DIRNAME}/../dnbg-workflow/scripts"
LIB="$SCRIPTS/lib-harness.sh"
FIXTURES="${BATS_TEST_DIRNAME}/fixtures"
SID=0b6c1e1a-1111-4222-8333-444455556666

setup() {
  export XDG_STATE_HOME="$BATS_TEST_TMPDIR/state"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/config"
  export CLAUDE_CODE_SESSION_ID=$SID
  unset DNBG_HARNESS CODEX_THREAD_ID CODEX_SESSION_ID ANTIGRAVITY_CONVERSATION_ID OPENCODE_SESSION_ID
}

lib() {  # <shell code run after sourcing the library>
  run bash -c ". '$LIB'; $1"
}

# The hook's side: what record-call.sh does for one shell call.
record() {  # <command> [session]
  bash -c '. "$1"; harness_record_call "$2" "$3"' _ "$LIB" "${2-$SID}" "$1"
}

# The check, run as a process of <shell>'s call.
check_as() {  # <shell-pid>
  run env FAKE_CALLER="$1" bash -c ". '$LIB'; harness_hooks_live"
}

calls_dir() { echo "$XDG_STATE_HOME/dnbg-plugins/claude/$SID/calls"; }

# --- identity and readers --------------------------------------------------------

@test "with no other harness's variables the harness is claude, with its session id" {
  lib 'echo "$HARNESS $(harness_session_id)"'
  [ "$output" = "claude $SID" ]
}

# A copy of the scripts at <dir>, as a harness's install would hold them.
install_at() {  # <dir>
  mkdir -p "$1"
  cp -R "$SCRIPTS" "$1/scripts"
  echo "$1/scripts/lib-harness.sh"
}

@test "the harness is the one whose install holds the copy, whatever the environment inherited" {
  local home="$BATS_TEST_TMPDIR/home" lib
  lib=$(install_at "$home/.gemini/config/plugins/dnbg-workflow")
  run env HOME="$home" ANTIGRAVITY_CONVERSATION_ID=a bash -c ". '$lib'; echo \$HARNESS \$(harness_session_id)"
  [ "$output" = "agy a" ]
  lib=$(install_at "$BATS_TEST_TMPDIR/workspace/.agents/plugins/dnbg-workflow")
  run env HOME="$home" ANTIGRAVITY_CONVERSATION_ID=a bash -c ". '$lib'; echo \$HARNESS \$(harness_session_id)"
  [ "$output" = "agy a" ]
  lib=$(install_at "$CLAUDE_CONFIG_DIR/plugins/cache/dnbg/dnbg-workflow/2026.12.1")
  run env HOME="$home" ANTIGRAVITY_CONVERSATION_ID=a ANTIGRAVITY_ROOT_CONVERSATION_ID=a \
    bash -c ". '$lib'; echo \$HARNESS \$(harness_session_id)"
  [ "$output" = "claude $SID" ]
  lib=$(install_at "$home/.cache/opencode/npm/git-dnbg-plugins-0d/179/node_modules/dnbg-plugins/dnbg-workflow")
  run env HOME="$home" OPENCODE_SESSION_ID=o ANTIGRAVITY_CONVERSATION_ID=a \
    bash -c ". '$lib'; echo \$HARNESS \$(harness_session_id)"
  [ "$output" = "opencode o" ]
}

@test "a copy no harness installed is Claude's, unless DNBG_HARNESS names one" {
  run env ANTIGRAVITY_CONVERSATION_ID=a CODEX_THREAD_ID=t OPENCODE_SESSION_ID=o bash -c ". '$LIB'; echo \$HARNESS"
  [ "$output" = claude ]
  run env DNBG_HARNESS=agy ANTIGRAVITY_CONVERSATION_ID=a bash -c ". '$LIB'; echo \$HARNESS \$(harness_session_id)"
  [ "$output" = "agy a" ]
}

# The install decides the harness, so nothing else reads a harness's own
# variables to choose one: they are read only in its entry file, for its
# identities. DNBG_HARNESS is read only by the one detection.
@test "no code but an entry file reads a harness's variables, and only the detection reads DNBG_HARNESS" {
  local root="${BATS_TEST_DIRNAME}/.."
  run git -C "$root" grep -n -E 'CLAUDE_CODE_SESSION_ID|ANTIGRAVITY_[A-Z_]+|CODEX_(THREAD|SESSION)_ID|OPENCODE_SESSION_ID' -- \
    'dnbg-*' ':!dnbg-workflow/scripts/harness/*' ':!*.md' ':!dnbg-workflow/evals/*'
  [ -z "$output" ] || { echo "$output"; false; }
  run git -C "$root" grep -n -E '\$\{?DNBG_HARNESS' -- 'dnbg-*' ':!*.md'
  [ "$(cut -d: -f1 <<<"$output" | sort -u)" = dnbg-workflow/scripts/lib-harness.sh ] || { echo "$output"; false; }
}

@test "Claude's root session is its own, and its claim id is that id's first 8 characters" {
  lib 'harness_root_session_id; harness_claim_id'
  [ "$output" = "$SID"$'\n'"${SID:0:8}" ]
  run env -u CLAUDE_CODE_SESSION_ID bash -c ". '$LIB'; harness_claim_id"
  [ -z "$output" ]
}

@test "the session-state directory is per harness and session under XDG_STATE_HOME" {
  lib 'harness_state_dir; harness_state_dir other-session'
  [ "${lines[0]}" = "$XDG_STATE_HOME/dnbg-plugins/claude/$SID" ]
  [ "${lines[1]}" = "$XDG_STATE_HOME/dnbg-plugins/claude/other-session" ]
}

@test "the session-state directory defaults under ~/.local/state" {
  run env -u XDG_STATE_HOME HOME=/home/x bash -c ". '$LIB'; harness_state_dir"
  [ "$output" = "/home/x/.local/state/dnbg-plugins/claude/$SID" ]
}

@test "no session id, or one that is not a path segment, has no state directory" {
  run env -u CLAUDE_CODE_SESSION_ID bash -c ". '$LIB'; harness_state_dir"
  [ "$status" -eq 1 ] && [ -z "$output" ]
  lib 'harness_state_dir ../x'
  [ "$status" -eq 1 ] && [ -z "$output" ]
}

@test "Claude's tool names per capability" {
  lib 'for c in shell file-edit question notify; do harness_tool $c; done'
  [ "$output" = $'Bash\nEdit|Write|NotebookEdit\nAskUserQuestion\nPushNotification' ]
}

@test "a hook input with an agent_id is a dispatched agent's" {
  lib "harness_hook_dispatched '{\"session_id\":\"s\",\"agent_id\":\"a1\"}'; harness_hook_dispatched '{\"session_id\":\"s\"}'"
  [ "$output" = $'1\n0' ]
}

@test "the context size reads from a fixture transcript" {
  mkdir -p "$CLAUDE_CONFIG_DIR/projects/-p"
  cp "$FIXTURES/context-size/transcript.jsonl" "$CLAUDE_CONFIG_DIR/projects/-p/$SID.jsonl"
  lib 'harness_context_size'
  [ "$output" = "result=OK tokens=72549" ]
}

# --- the call's command ------------------------------------------------------------

@test "Claude's real argv reads back the command exactly, quotes and newlines included" {
  fake_ps_setup
  fake_shell 4300 "Sat Dec 12 20:00:00 2026" "$(cat "$FIXTURES/harness/claude-ps-command.txt")"
  expected='mkdir -p /Users/someone/git/dnbg-plugins/.worktrees/harness-interface-claude/tests/fixtures/harness; p=$$; while :; do pp=$(ps -o ppid= -p $p | tr -d '"' '"'); [ "$pp" = "$CLAUDE_PID" ] && break; p=$pp; done
echo "it'"'"'s \"quoted\" and '"'"'single'"'"'" >/dev/null
ps -ww -o command= -p $p | sed "s#/Users/someone/#/Users/someone/#g" > /Users/someone/git/dnbg-plugins/.worktrees/harness-interface-claude/tests/fixtures/harness/claude-ps-command.txt; cat /Users/someone/git/dnbg-plugins/.worktrees/harness-interface-claude/tests/fixtures/harness/claude-ps-command.txt; claude --version'
  run env FAKE_CALLER=4300 bash -c ". '$LIB'; harness_call_shell; printf '%s|%s|%s' \"\$CALL_PID\" \"\$CALL_START\" \"\${CALL_COMMANDS[0]}\""
  [ "$status" -eq 0 ]
  [ "$output" = "4300|SatDec122000002026|$expected" ]
}

@test "on /proc the argv is read from cmdline, NUL-separated" {
  fake_ps_setup
  fake_shell 4301 "Sat Dec 12 20:00:00 2026" "unused"
  mkdir -p "$DNBG_PROC_ROOT/4301"
  printf '/bin/bash\0-c\0%s\0' "$(claude_argv $'echo "a b"\nls')" > "$DNBG_PROC_ROOT/4301/cmdline"
  run env FAKE_CALLER=4301 bash -c ". '$LIB'; harness_call_shell; printf '%s' \"\${CALL_COMMANDS[0]}\""
  [ "$output" = $'echo "a b"\nls' ]
}

@test "a wrapper in front of the shell, and a braced eval, still read" {
  fake_ps_setup
  fake_shell 4303 "Sat Dec 12 20:00:00 2026" \
    "/usr/bin/sandbox-exec -p (version 1) /bin/zsh -c source /s.sh && { eval 'echo '\"'\"'x y'\"'\"''; } && pwd -P >| /tmp/c"
  run env FAKE_CALLER=4303 bash -c ". '$LIB'; harness_call_shell; printf '%s' \"\${CALL_COMMANDS[0]}\""
  [ "$output" = "echo 'x y'" ]
}

@test "on ps, a literal backslash and octal digits in the command still match" {
  fake_ps_setup
  # ps prints a newline as \012 and a backslash as itself, so this argv is
  # what a command holding a literal \033 looks like.
  cmd='printf '"'"'\033[1m'"'"'; claim-issue.sh o/r 1'
  fake_shell 5001 "Mon Jan  5 10:00:00 2026" "$(claude_argv "$cmd")"
  record "$cmd"
  check_as 5001
  [ "$status" -eq 0 ]
}

@test "without CLAUDE_PID, the call's shell is the nearest ancestor of Claude's shape" {
  fake_ps_setup
  unset CLAUDE_PID
  fake_shell 4304 "Sat Dec 12 20:00:00 2026" "$(claude_argv 'x.sh')"
  echo 77 > "$PS_TABLE/4304/ppid"
  mkdir -p "$PS_TABLE/77"; echo 1 > "$PS_TABLE/77/ppid"; echo node > "$PS_TABLE/77/command"
  run env -u CLAUDE_PID FAKE_CALLER=4304 bash -c ". '$LIB'; harness_call_shell; printf '%s|%s' \"\$CALL_PID\" \"\${CALL_COMMANDS[0]}\""
  [ "$output" = "4304|x.sh" ]
}

@test "a run the call cannot rename is reported as an unwritable state directory" {
  [ "$(id -u)" != 0 ] || skip "root renames in a read-only directory"
  fake_ps_setup
  fake_shell 5001 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'x.sh')"
  record 'x.sh'
  chmod a-w "$(calls_dir)"/*
  check_as 5001
  chmod u+w "$(calls_dir)"/*
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = state-not-writable ]
  [[ "${lines[1]}" == *"cannot write to"* ]]
}

@test "an argv of an unknown shape fails with its own message, not the hooks fix" {
  fake_ps_setup
  fake_shell 4302 "Sat Dec 12 20:00:00 2026" "/bin/zsh -c run-something-else"
  record 'run-something-else'
  check_as 4302
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = unreadable-command ]
  [[ "${lines[1]}" == *"cannot read this harness's command line"*"Update dnbg"* ]]
  [[ "$output" != *"Enable the dnbg-workflow plugin"* ]]
}

@test "no claude ancestor is an unreadable command line" {
  fake_ps_setup
  echo 1 > "$PS_TABLE/caller"
  check_as ""
  [ "${lines[0]}" = unreadable-command ]
}

# --- the liveness check ----------------------------------------------------------

@test "passes when the record's command is the call's, quotes included" {
  fake_ps_setup
  cmd=$'claim-issue.sh o/r 1 --title "it\'s here"'
  fake_shell 5001 "Mon Jan  5 10:00:00 2026" "$(claude_argv "$cmd")"
  record "$cmd"
  check_as 5001
  [ "$status" -eq 0 ] && [ -z "$output" ]
  ls "$(calls_dir)"/*/claimed-5001-MonJan51000002026
}

@test "passes however long after the hook the shell started, and after a long command earlier in the call" {
  fake_ps_setup
  cmd='sleep 3600; claim-issue.sh o/r 1'
  fake_shell 5001 "Tue Jan  6 10:00:00 2026" "$(claude_argv "$cmd")"
  record "$cmd"
  touch -t 202601010000 "$(calls_dir)"/*/run.*
  check_as 5001
  [ "$status" -eq 0 ]
}

@test "a second entry script in the same call passes" {
  fake_ps_setup
  fake_shell 5001 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'a.sh; b.sh')"
  record 'a.sh; b.sh'
  check_as 5001
  [ "$status" -eq 0 ]
  check_as 5001
  [ "$status" -eq 0 ]
}

@test "two different commands whose hooks ran before either shell started each pass" {
  fake_ps_setup
  record 'claim-issue.sh o/r 1'
  record 'as-role.sh author o/r -- gh pr edit 2'
  fake_shell 5001 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'claim-issue.sh o/r 1')"
  fake_shell 5002 "Mon Jan  5 10:00:01 2026" "$(claude_argv 'as-role.sh author o/r -- gh pr edit 2')"
  check_as 5002
  [ "$status" -eq 0 ]
  check_as 5001
  [ "$status" -eq 0 ]
}

@test "two identical commands running at once each claim their own run" {
  fake_ps_setup
  record 'claim-issue.sh o/r 1'
  record 'claim-issue.sh o/r 1'
  fake_shell 5001 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'claim-issue.sh o/r 1')"
  fake_shell 5002 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'claim-issue.sh o/r 1')"
  fake_shell 5003 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'claim-issue.sh o/r 1')"
  check_as 5001
  [ "$status" -eq 0 ]
  check_as 5002
  [ "$status" -eq 0 ]
  check_as 5003
  [ "$status" -eq 1 ] && [ "${lines[0]}" = hooks-not-live ]
}

@test "two checks racing for one run: one claims it, the other the next run or none" {
  fake_ps_setup
  fake_shell 5001 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'x.sh')"
  fake_shell 5002 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'x.sh')"
  for _ in 1 2 3 4 5; do
    rm -rf "$(calls_dir)"
    record 'x.sh'
    FAKE_CALLER=5001 bash -c ". '$LIB'; harness_hooks_live >/dev/null && echo pass" > "$BATS_TEST_TMPDIR/a" &
    FAKE_CALLER=5002 bash -c ". '$LIB'; harness_hooks_live >/dev/null && echo pass" > "$BATS_TEST_TMPDIR/b" &
    wait
    [ "$(cat "$BATS_TEST_TMPDIR/a" "$BATS_TEST_TMPDIR/b" | grep -c pass)" -eq 1 ]
    [ "$(find "$(calls_dir)" -name 'claimed-*' | wc -l | tr -d ' ')" -eq 1 ]
  done
  # With a second run, both pass.
  rm -rf "$(calls_dir)"
  record 'x.sh'; record 'x.sh'
  FAKE_CALLER=5001 bash -c ". '$LIB'; harness_hooks_live >/dev/null && echo pass" > "$BATS_TEST_TMPDIR/a" &
  FAKE_CALLER=5002 bash -c ". '$LIB'; harness_hooks_live >/dev/null && echo pass" > "$BATS_TEST_TMPDIR/b" &
  wait
  [ "$(cat "$BATS_TEST_TMPDIR/a" "$BATS_TEST_TMPDIR/b" | grep -c pass)" -eq 2 ]
}

@test "fails with the fix named when the command has no record" {
  fake_ps_setup
  fake_shell 5001 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'claim-issue.sh o/r 1')"
  record 'some other command'
  check_as 5001
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = hooks-not-live ]
  [[ "${lines[1]}" == *"Enable the dnbg-workflow plugin"*"trust"*"fresh session"* ]]
}

@test "an identical command repeated without a new hook run fails" {
  fake_ps_setup
  record 'claim-issue.sh o/r 1'
  fake_shell 5001 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'claim-issue.sh o/r 1')"
  fake_shell 5002 "Mon Jan  5 10:05:00 2026" "$(claude_argv 'claim-issue.sh o/r 1')"
  check_as 5001
  [ "$status" -eq 0 ]
  check_as 5002
  [ "$status" -eq 1 ] && [ "${lines[0]}" = hooks-not-live ]
}

@test "skipped when there is no session id" {
  fake_ps_setup
  run env -u CLAUDE_CODE_SESSION_ID FAKE_CALLER=5001 bash -c ". '$LIB'; harness_hooks_live"
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

# --- garbage ------------------------------------------------------------------------

@test "a record sweeps session directories untouched for three days and keeps a fresh one" {
  root="$XDG_STATE_HOME/dnbg-plugins/claude"
  mkdir -p "$root/old-session/calls" "$root/fresh-session/calls"
  touch -t 202001010000 "$root/old-session"
  record 'ls'
  [ ! -e "$root/old-session" ]
  [ -d "$root/fresh-session" ]
  [ -d "$root/$SID" ]
}

@test "a record removes unclaimed runs over a day old and keeps claimed and newer ones" {
  record 'old'
  record 'new'
  calls=$(calls_dir)
  touch -t 202001010000 "$calls"/*/run.*
  claimed="$(dirname "$(ls "$calls"/*/run.* | head -1)")/claimed-1-x"
  touch -t 202001010000 "$claimed"
  record 'newest'
  [ "$(find "$calls" -name 'run.*' | wc -l | tr -d ' ')" -eq 1 ]
  [ -e "$claimed" ]
}

# --- who runs the check ----------------------------------------------------------

@test "claim-issue.sh runs the check, and refuses when the hooks did not run" {
  fake_ps_setup
  fake_shell 5001 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'claim-issue.sh o/r 1')"
  fake_caller 5001
  run "$SCRIPTS/claim-issue.sh" o/r 1
  [[ "$output" == *"result=ERROR reason=hooks-not-live now="* ]]
}

@test "as-role.sh's role write runs the check and runs nothing when the hooks did not run" {
  fake_ps_setup
  fake_shell 5001 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'as-role.sh author o/r -- touch x')"
  fake_caller 5001
  cd "$BATS_TEST_TMPDIR"
  run "$SCRIPTS/as-role.sh" author o/r -- touch ran
  [ "$status" -eq 125 ]
  [[ "$output" == *"as-role.sh: result=ERROR reason=hooks-not-live"* ]]
  [ ! -e "$BATS_TEST_TMPDIR/ran" ]
}

@test "as-role.sh's read-only modes and the credential helper's call do not run the check" {
  fake_ps_setup
  fake_shell 5001 "Mon Jan  5 10:00:00 2026" "$(claude_argv 'as-role.sh --roles')"
  fake_caller 5001
  for args in "--login author o/r" "--roles" "--fallbacks"; do
    # shellcheck disable=SC2086
    run "$SCRIPTS/as-role.sh" $args
    [[ "$output" != *hooks-not-live* ]]
  done
  run "$SCRIPTS/as-role.sh" author github.com/o/r -- "$SCRIPTS/git-credential-as-role.sh" --answer </dev/null
  [[ "$output" != *hooks-not-live* ]]
}
