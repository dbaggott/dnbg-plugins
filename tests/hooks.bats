#!/usr/bin/env bats
#
# End-to-end tests for the blocking hooks, driven through the same interface
# Claude Code uses: a JSON payload on stdin, and an exit code out. 0 allows, 2
# blocks.
#
# These run against real git repositories rather than mocks, because most of
# what the hooks decide — is this a worktree, is this file tracked — is answered
# by git itself. A mock would test the test.

# Required before `run` accepts an expected-status flag; the fail-open tests at
# the bottom of this file use `run -1`. CI pins bats 1.13.0, well past this.
bats_require_minimum_version 1.5.0

HOOKS="${BATS_TEST_DIRNAME}/../dnbg-workflow/hooks"

setup() {
  TMP="$(mktemp -d)"
  # Options files of the test's own, so the operator's cannot answer.
  export XDG_CONFIG_HOME="$TMP/xdg" CLAUDE_CONFIG_DIR="$TMP/claude"
  REPO="$TMP/repo"
  mkdir -p "$REPO"
  git -C "$REPO" init -q
  git -C "$REPO" config user.email t@t
  git -C "$REPO" config user.name t
  echo tracked > "$REPO/tracked.txt"
  git -C "$REPO" add tracked.txt
  git -C "$REPO" commit -qm init
  set_origin 'git@github.com:acme-corp/repo.git'
  # A transcript the issue-create check must never read.
  TRANSCRIPT="$TMP/transcript.jsonl"
  printf '{"role":"user","content":"hi"}\n' > "$TRANSCRIPT"
}

teardown() { rm -rf "$TMP"; }

set_origin() {
  git -C "$REPO" remote remove origin 2>/dev/null || true
  git -C "$REPO" remote add origin "$1"
}

# Edit/Write payloads name the file `file_path`; NotebookEdit uses
# `notebook_path`. Both are exercised below.
edit_payload() {
  printf '{"tool_name":"%s","tool_input":{"%s":"%s"}}' "${2:-Edit}" "${3:-file_path}" "$1"
}

# The payload reaches the hook on stdin via a file, never by interpolation into a
# quoted command string. The interpolated form held only while no test command
# contained a single quote; the first one that did would have broken in the
# harness, as a shell quoting error nowhere near the test that caused it.
#
# The owners value is `local` before it is exported, so it reaches this hook and
# no further. Exporting it unscoped would leave the first call's owners standing
# for a second call in the same test — no test does that today, which is exactly
# when the cheap version of this is worth taking.
run_hook() {  # <hook-script> <payload>
  local DNBG_WORKFLOW_OWNERS="${OWNERS-acme-corp}"
  local DNBG_WORKFLOW_WORKTREE_PATH="${WORKTREE_PATH-}"
  export DNBG_WORKFLOW_OWNERS DNBG_WORKFLOW_WORKTREE_PATH
  printf '%s' "$2" > "$TMP/payload.json"
  run "$HOOKS/adapters/claude.sh" check "${1%.sh}" < "$TMP/payload.json"
}

run_worktree_hook() {  # <payload>
  run_hook check-worktree.sh "$1"
}

bash_payload() {  # <command> [transcript-override]
  jq -cn --arg c "$1" --arg cwd "$REPO" --arg t "${2-$TRANSCRIPT}" \
    '{tool_name:"Bash", tool_input:{command:$c}, cwd:$cwd, transcript_path:$t}'
}

run_issue_hook() {  # <payload>
  run_hook check-issue-create.sh "$1"
}

# --- check-worktree ----------------------------------------------------------

@test "blocks a tracked file in the main checkout of a covered repo" {
  run_worktree_hook "$(edit_payload "$REPO/tracked.txt")"
  [ "$status" -eq 2 ]
  [[ "$output" == *"BLOCKED by dnbg-workflow:check-worktree"* ]]
}

# The block message names the worktree root twice — in the `git worktree add`
# that creates it, and in the path the edit is told to retry against. Both are
# asserted, because an agent that is blocked acts on this text and nothing else.
# These two match the retry path by its root segment, since the repo root under
# `mktemp -d` differs per run; the symlink test below asserts it end-to-end.

@test "the block message names the default worktree root" {
  run_worktree_hook "$(edit_payload "$REPO/tracked.txt")"
  [ "$status" -eq 2 ]
  [[ "$output" == *"git worktree add .worktrees/<branch-name>"* ]]
  [[ "$output" == *"/.worktrees/<branch-name>/"* ]]
}

@test "the block message names a configured worktree root instead" {
  # A message naming a directory the rest of the session is told not to use is
  # worse than no message at all.
  WORKTREE_PATH=wt run_worktree_hook "$(edit_payload "$REPO/tracked.txt")"
  [ "$status" -eq 2 ]
  [[ "$output" == *"git worktree add wt/<branch-name>"* ]]
  [[ "$output" == *"/wt/<branch-name>/"* ]]
  [[ "$output" != *".worktrees"* ]]
}

@test "the block message falls back to the default on a rejected worktree root" {
  # The gate resolves through the same helper as the session-start note, so a
  # value that note rejected cannot reappear here as a runnable instruction.
  WORKTREE_PATH=/tmp/wt run_worktree_hook "$(edit_payload "$REPO/tracked.txt")"
  [ "$status" -eq 2 ]
  [[ "$output" == *"git worktree add .worktrees/<branch-name>"* ]]
  [[ "$output" != *"/tmp/wt"* ]]
}

# A symlinked route to the repo is the ordinary case, not a contrived one: on
# macOS `/tmp` is a link to `/private/tmp`, so any session working out of a temp
# checkout arrives this way, as do symlinked home and project directories.
@test "the block message stays repo-relative through a symlinked path" {
  # The repo root the message is built from is resolved; the payload's path is
  # not. Every command the blocked agent is handed is assembled from the file's
  # path, so an absolute one here sends it to a location that cannot exist.
  ln -s "$REPO" "$TMP/link"
  run_worktree_hook "$(edit_payload "$TMP/link/tracked.txt")"
  [ "$status" -eq 2 ]
  [[ "$output" == *"File: tracked.txt"* ]]
  [[ "$output" == *"/.worktrees/<branch-name>/tracked.txt"* ]]
  # The two shapes a prefix strip produces: the payload's spelling
  # surviving into the message, and a retry path that is two absolute paths
  # joined at a `//`.
  [[ "$output" != *"$TMP/link"* ]]
  [[ "$output" != *"//"* ]]
}

@test "allows an untracked file reached through a symlinked path" {
  ln -s "$REPO" "$TMP/link"
  echo new > "$REPO/untracked.txt"
  run_worktree_hook "$(edit_payload "$TMP/link/untracked.txt")"
  [ "$status" -eq 0 ]
}

# git C-quotes an awkward name by default, which is the same defect as the
# symlinked one — a name in the message that no command will accept. The three
# cases span the classes git quotes separately: `core.quotePath` governs the
# non-ASCII one alone, so a fix resting on it leaves the other two escaped.
@test "the block message names an awkwardly-named file unescaped" {
  local name
  # jq rather than `edit_payload`, whose printf cannot carry a quote or a tab
  # through a JSON string.
  for name in 'tracked-æ.txt' 'tracked-"q.txt' "$(printf 'tracked-\tt.txt')"; do
    echo tracked > "$REPO/$name"
    git -C "$REPO" add -- "$name"
    git -C "$REPO" commit -qm awkward
    run_worktree_hook "$(jq -cn --arg p "$REPO/$name" \
      '{tool_name:"Edit",tool_input:{file_path:$p}}')"
    [ "$status" -eq 2 ]
    [[ "$output" == *"File: $name"* ]]
    # The C-quoted forms of the three: \303 for the byte, \" for the quote, \t
    # for the tab. A backslash reaching the message at all is the defect.
    [[ "$output" != *'\'* ]]
  done
}

@test "allows the same file inside a worktree" {
  # The discriminator is that a worktree's .git is a file, not a directory.
  git -C "$REPO" worktree add -q "$TMP/wt" -b wt
  run_worktree_hook "$(edit_payload "$TMP/wt/tracked.txt")"
  [ "$status" -eq 0 ]
}

@test "allows an untracked file in the main checkout" {
  echo new > "$REPO/untracked.txt"
  run_worktree_hook "$(edit_payload "$REPO/untracked.txt")"
  [ "$status" -eq 0 ]
}

@test "allows a tracked file when the remote is a non-GitHub host" {
  # Same owner name, different forge: the gate is scoped to GitHub hosts, since
  # the flow it enforces runs `gh`, which cannot work against this remote.
  set_origin 'https://gitlab.com/acme-corp/repo.git'
  run_worktree_hook "$(edit_payload "$REPO/tracked.txt")"
  [ "$status" -eq 0 ]
}

@test "still blocks the same owner on github.com" {
  # The other half of the pair — host scoping must not have disabled the gate.
  set_origin 'https://github.com/acme-corp/repo.git'
  run_worktree_hook "$(edit_payload "$REPO/tracked.txt")"
  [ "$status" -eq 2 ]
}

@test "gh issue create is not gated for a non-GitHub remote" {
  set_origin 'https://gitlab.com/acme-corp/repo.git'
  run_issue_hook "$(bash_payload 'gh issue create --title x')"
  [ "$status" -eq 0 ]
}

@test "allows a tracked file when the owner is not covered" {
  set_origin 'git@github.com:someone-else/repo.git'
  run_worktree_hook "$(edit_payload "$REPO/tracked.txt")"
  [ "$status" -eq 0 ]
}

@test "allows everything when owners is empty" {
  OWNERS='' run_worktree_hook "$(edit_payload "$REPO/tracked.txt")"
  [ "$status" -eq 0 ]
}

@test "blocks a NotebookEdit, which names its target notebook_path" {
  cp "$REPO/tracked.txt" "$REPO/nb.ipynb"
  git -C "$REPO" add nb.ipynb && git -C "$REPO" commit -qm nb
  run_worktree_hook "$(edit_payload "$REPO/nb.ipynb" NotebookEdit notebook_path)"
  [ "$status" -eq 2 ]
}

@test "ignores tools it does not gate" {
  run_worktree_hook "$(edit_payload "$REPO/tracked.txt" Read)"
  [ "$status" -eq 0 ]
}

@test "allows a path outside any git repository" {
  echo x > "$TMP/loose.txt"
  run_worktree_hook "$(edit_payload "$TMP/loose.txt")"
  [ "$status" -eq 0 ]
}

# --- check-issue-create ------------------------------------------------------

@test "blocks gh issue create in a covered repo without the skill loaded" {
  run_issue_hook "$(bash_payload 'gh issue create --title x')"
  [ "$status" -eq 2 ]
  [[ "$output" == *"BLOCKED by dnbg-workflow:check-issue-create"* ]]
}

@test "allows the filing script's command line, which runs no bare gh issue create" {
  run_issue_hook "$(bash_payload '"/p/skills/issue-workflow/../../scripts/file-issue.sh" author acme-corp/repo --title x --body-file /tmp/b')"
  [ "$status" -eq 0 ]
}

@test "the block message names issue-workflow and never the filing script" {
  run_issue_hook "$(bash_payload 'gh issue create --title x')"
  [ "$status" -eq 2 ]
  [[ "$output" == *"issue-workflow"* ]]
  [[ "$output" != *"file-issue"* ]]
}

@test "reads no transcript: a session that loaded the skill is still blocked on a bare create" {
  printf '{"skill":"dnbg-workflow:issue-workflow"}\n' > "$TRANSCRIPT"
  run_issue_hook "$(bash_payload 'gh issue create --title x' | jq -c '. + {agent_id:"a1"}')"
  [ "$status" -eq 2 ]
  run grep -n 'transcript' "$HOOKS/checks/check-issue-create.sh"
  [ "$status" -eq 1 ]
}

@test "honours a quoted --repo argument" {
  run_issue_hook "$(bash_payload 'gh issue create --repo "acme-corp/other" --title x')"
  [ "$status" -eq 2 ]
}

@test "an uncovered --repo overrides the covered cwd" {
  run_issue_hook "$(bash_payload 'gh issue create --repo someone-else/other --title x')"
  [ "$status" -eq 0 ]
}

@test "an earlier unrelated --repo does not decide the verdict" {
  # The segment scan starts at `gh issue create`; without it the first --repo,
  # belonging to a different command, would be read as this one's target.
  run_issue_hook "$(bash_payload 'gh pr list --repo someone-else/x && gh issue create --title y')"
  [ "$status" -eq 2 ]
}

@test "a line-continuation does not hide the command" {
  run_issue_hook "$(bash_payload 'gh issue \
create --title x')"
  [ "$status" -eq 2 ]
}

# --- the gate matches a COMMAND, not a mention of one -----------------------
#
# Every case below is a command that creates no issue.

@test "a quoted mention in a commit message is not an issue creation" {
  run_issue_hook "$(bash_payload 'git commit -m "document the gh issue create gate"')"
  [ "$status" -eq 0 ]
}

@test "a quoted mention in a review body is not an issue creation" {
  run_issue_hook "$(bash_payload 'gh api repos/o/r/pulls/58/reviews -f body="I blocked your gh issue create call"')"
  [ "$status" -eq 0 ]
}

@test "a payload carrying a single quote reaches the hook intact" {
  # The harness guard for run_hook. Interpolated into the command the harness
  # builds, this payload would never reach the hook, dying as a shell quoting
  # error rather than failing the assertion.
  run_issue_hook "$(bash_payload "git commit -m \"don't document the gh issue create gate\"")"
  [ "$status" -eq 0 ]
}

@test "a mention inside a heredoc body is not an issue creation" {
  # The case quote-stripping alone does not cover, and the most common one here:
  # a heredoc body is not quoted, and heredocs are how commit messages and PR
  # bodies get written in this repo. Command-position matching is what catches it.
  run_issue_hook "$(bash_payload 'git commit -F - <<MSG
document the gh issue create gate
MSG')"
  [ "$status" -eq 0 ]
}

@test "a real invocation after a separator is still gated" {
  # The other half: narrowing the match must not open a hole. An invocation is a
  # command wherever it sits in the line.
  run_issue_hook "$(bash_payload 'git add -A && gh issue create --title x')"
  [ "$status" -eq 2 ]
}

@test "an env-prefixed invocation is still gated" {
  # Anchoring the match straight to `gh` un-gates it — a hole worse than the
  # over-blocking the anchor prevents, because it fails OPEN.
  run_issue_hook "$(bash_payload 'env -u GH_TOKEN gh issue create --title x')"
  [ "$status" -eq 2 ]
}

@test "a var-assignment prefix is still gated" {
  run_issue_hook "$(bash_payload 'GH_TOKEN=abc gh issue create --title x')"
  [ "$status" -eq 2 ]
}

@test "a prefixed invocation after a separator is still gated" {
  run_issue_hook "$(bash_payload 'git add -A && env -u GH_TOKEN gh issue create --title x')"
  [ "$status" -eq 2 ]
}

# Every role's write runs behind the resolver, so `as-role.sh <role> <repo> --`
# is a prefix like `env -u GH_TOKEN`, whether its path is quoted or not.
@test "an as-role-prefixed invocation is still gated" {
  run_issue_hook "$(bash_payload 'dnbg-workflow/scripts/as-role.sh author o/r -- gh issue create --title x')"
  [ "$status" -eq 2 ]
}

@test "an as-role prefix with a quoted path and repo is still gated" {
  run_issue_hook "$(bash_payload '"/p/scripts/as-role.sh" author "o/r" -- gh issue create --title x')"
  [ "$status" -eq 2 ]
}

@test "an as-role-prefixed invocation after a separator is still gated" {
  run_issue_hook "$(bash_payload 'cd /tmp && "/p/as-role.sh" author o/r -- gh issue create --title x')"
  [ "$status" -eq 2 ]
}

@test "an as-role-prefixed gh issue edit is not gated" {
  run_issue_hook "$(bash_payload '"/p/as-role.sh" author o/r -- gh issue edit 5 --add-label x')"
  [ "$status" -eq 0 ]
}

@test "ignores gh issue edit" {
  run_issue_hook "$(bash_payload 'gh issue edit 5 --add-label x')"
  [ "$status" -eq 0 ]
}

@test "ignores non-Bash tools" {
  run_issue_hook "$(edit_payload "$REPO/tracked.txt")"
  [ "$status" -eq 0 ]
}

# --- check-retrospectives -----------------------------------------------------
#
# The skills run the script by a quoted path, so every invocation below does.

RETRO='"/p/dnbg-workflow/scripts/write-retrospective.sh"'

# With no value, the option is unset rather than empty, as in a real session
# that never set it.
run_retro_hook() {  # <command> [retrospectives-option-value]
  if [ "$#" -gt 1 ]; then
    local DNBG_WORKFLOW_RETROSPECTIVES="$2"
    export DNBG_WORKFLOW_RETROSPECTIVES
  else
    unset DNBG_WORKFLOW_RETROSPECTIVES
  fi
  run_hook check-retrospectives.sh "$(bash_payload "$1")"
}

@test "retrospectives off: blocks --begin" {
  run_retro_hook "$RETRO --begin"
  [ "$status" -eq 2 ]
  [[ "$output" == *"BLOCKED by dnbg-workflow:check-retrospectives"* ]]
  [[ "$output" == *"retrospectives are off"* ]]
}

@test "retrospectives off: blocks the write form" {
  run_retro_hook "$RETRO abc123 --role=author --issue=https://github.com/o/r/issues/1 --body=/d/r.md"
  [ "$status" -eq 2 ]
}

@test "retrospectives off: blocks --post-usage" {
  run_retro_hook "$RETRO --post-usage=/d/r.md"
  [ "$status" -eq 2 ]
}

@test "retrospectives off: blocks --begin chained after a cleanup with &&" {
  run_retro_hook "\"/p/scripts/post-merge.sh\" o/r 5 && $RETRO --begin"
  [ "$status" -eq 2 ]
}

@test "retrospectives off: blocks --begin chained after a cleanup with ;" {
  run_retro_hook "\"/p/scripts/post-merge.sh\" o/r 5; $RETRO --begin"
  [ "$status" -eq 2 ]
}

@test "retrospectives off: blocks an unquoted path and a single-quoted one" {
  run_retro_hook "/p/dnbg-workflow/scripts/write-retrospective.sh --begin"
  [ "$status" -eq 2 ]
  run_retro_hook "'/p/scripts/write-retrospective.sh' --begin"
  [ "$status" -eq 2 ]
}

@test "retrospectives off: blocks the script run through bash" {
  run_retro_hook "bash $RETRO --begin"
  [ "$status" -eq 2 ]
}

@test "unset, empty and unreadable values are off" {
  run_retro_hook "$RETRO --begin"
  [ "$status" -eq 2 ]
  run_retro_hook "$RETRO --begin" ''
  [ "$status" -eq 2 ]
  run_retro_hook "$RETRO --begin" on
  [ "$status" -eq 2 ]
  run_retro_hook "$RETRO --begin" false
  [ "$status" -eq 2 ]
}

@test "retrospectives on: allows all three forms" {
  run_retro_hook "$RETRO --begin" true
  [ "$status" -eq 0 ]
  run_retro_hook "$RETRO abc123 --role=author --issue=https://github.com/o/r/issues/1 --body=/d/r.md" true
  [ "$status" -eq 0 ]
  run_retro_hook "$RETRO --post-usage=/d/r.md" true
  [ "$status" -eq 0 ]
}

@test "retrospectives off: a mention in a quoted commit message is allowed" {
  run_retro_hook 'git commit -m "gate write-retrospective.sh --begin on the option"'
  [ "$status" -eq 0 ]
}

@test "retrospectives off: a quoted path to another script naming it is allowed" {
  run_retro_hook '"/p/scripts/session-usage.sh" "/p/write-retrospective.sh.md"'
  [ "$status" -eq 0 ]
}

@test "retrospectives off: reading the script is allowed" {
  run_retro_hook "sed -n 1,60p $RETRO"
  [ "$status" -eq 0 ]
}

@test "retrospectives off: a mid-line mention in a heredoc body is allowed" {
  run_retro_hook 'git commit -F - <<MSG
block "write-retrospective.sh" when off, and write-retrospective.sh --begin too
MSG'
  [ "$status" -eq 0 ]
}

@test "retrospectives off: an as-role prefix with a quoted path does not hide the script" {
  run_retro_hook "\"/p/as-role.sh\" author o/r -- $RETRO --begin"
  [ "$status" -eq 2 ]
}

@test "retrospectives off: a backticked name after a separator in a heredoc is allowed" {
  run_retro_hook 'git commit -F - <<MSG
Off by default; `write-retrospective.sh` is blocked (`write-retrospective.sh`).
MSG'
  [ "$status" -eq 0 ]
}

@test "check-retrospectives ignores non-Bash tools" {
  run_hook check-retrospectives.sh "$(edit_payload "$REPO/tracked.txt")"
  [ "$status" -eq 0 ]
}

# --- check-picker-notify -----------------------------------------------------
#
# Each call below is one hook run, so a test reads as the sequence of tool calls
# a session makes. `SESSION`, `PROMPT` and `AGENT` set the payload's ids.

picker_payload() {  # <event> <tool>
  jq -cn --arg e "$1" --arg n "$2" --arg s "${SESSION-s1}" --arg p "${PROMPT-p1}" --arg a "${AGENT-}" \
    '{hook_event_name:$e, tool_name:$n, tool_input:{questions:[]}}
     + (if $s == "" then {} else {session_id:$s} end)
     + (if $p == "" then {} else {prompt_id:$p} end)
     + (if $a == "" then {} else {agent_id:$a, agent_type:"general-purpose"} end)'
}

picker_hook() {  # <event> <tool>
  local XDG_STATE_HOME="${STATE-$TMP/state}"
  export XDG_STATE_HOME
  run_hook check-picker-notify.sh "$(picker_payload "$1" "$2")"
}

notify() { picker_hook PreToolUse PushNotification; [ "$status" -eq 0 ] && [ -z "$output" ]; }
ask() { picker_hook PreToolUse AskUserQuestion; }
answered() { picker_hook PostToolUse AskUserQuestion; [ "$status" -eq 0 ] && [ -z "$output" ]; }
allowed() { [ "$status" -eq 0 ] && [ -z "$output" ]; }
blocked() { [ "$status" -eq 2 ] && [[ "$output" == *"BLOCKED by dnbg-workflow:check-picker-notify"* ]]; }

@test "picker: blocks with no PushNotification call" {
  ask
  blocked
  [[ "$output" == *'"Notify when the operator owes an action"'* ]]
}

@test "picker: allows, silently, a picker a PushNotification precedes" {
  notify
  ask
  allowed
}

@test "picker: a notification from before the operator's last prompt does not count" {
  PROMPT=p1 notify
  PROMPT=p2 ask
  blocked
}

@test "picker: one notification covers one picker" {
  notify
  ask
  allowed
  answered
  ask
  blocked
}

@test "picker: allows the picker re-issued after a block, once" {
  ask
  blocked
  ask
  allowed
  answered
  ask
  blocked
}

@test "picker: a block does not excuse a picker under a later prompt" {
  PROMPT=p1 ask
  blocked
  PROMPT=p2 ask
  blocked
}

@test "picker: a notification landing after a block changes nothing" {
  # The lost race, when both calls are in one message.
  ask
  blocked
  notify
  ask
  allowed
  answered
  ask
  blocked
}

@test "picker: one with no PostToolUse leaves the notification standing" {
  notify
  ask
  allowed
  ask
  allowed
}

@test "picker: a subagent's calls are allowed and leave the marker untouched" {
  AGENT=a1 ask
  allowed
  AGENT=a1 notify
  ask
  blocked
  AGENT=a1 answered
  AGENT=a1 PROMPT=p2 notify
  ask
  allowed
}

@test "picker: two sessions do not share a marker" {
  SESSION=s1 notify
  SESSION=s2 ask
  blocked
  SESSION=s2 answered
  SESSION=s1 ask
  allowed
}

@test "picker: without a prompt_id, a notification still covers one picker" {
  PROMPT='' ask
  blocked
  PROMPT='' answered
  PROMPT='' notify
  PROMPT='' ask
  allowed
}

@test "picker: allows when the marker cannot be written" {
  # A file where the state directory should be fails for root too.
  echo > "$TMP/not-a-dir"
  STATE="$TMP/not-a-dir" picker_hook PreToolUse PushNotification
  [ "$status" -eq 0 ]
  STATE="$TMP/not-a-dir" ask
  [ "$status" -eq 0 ]
}

@test "picker: allows with no session_id" {
  SESSION='' ask
  allowed
}

@test "picker: the marker lives in the session-state directory" {
  notify
  [ -f "$TMP/state/dnbg-plugins/claude/s1/picker-notify" ]
  [ "$(cat "$TMP/state/dnbg-plugins/claude/s1/picker-notify")" = p1 ]
}

@test "check-picker-notify ignores other tools" {
  picker_hook PreToolUse Bash
  allowed
  [ ! -e "$TMP/state/dnbg-plugins/claude/s1/picker-notify" ]
}

# --- write-crook-label: the turn-start, turn-end and session-start hook ----------
#
# A fake `hc` stands in for Herdr. `ls` lists $HC_TERMS, by default t2, t3
# and m/t3, a terminal on another machine. `get` prints one: t3 with $HC_CROOK
# as its `crook` label when set, and as its foreground pid the process
# group in $TMP/group, or $HC_PID when set, none when set empty; m/t3 with
# that same pid, and t2 with pid 1, each with no label. It fails with
# HC_FAIL=get. `label` records its terminal and value in $TMP/label, or fails
# with HC_FAIL=label. Pid 4242, the fixtures' pid, stands for that group in
# $HC_CROOK and in the labels read back. With no label counting turns on the
# terminal, a turn end writes turn 1. Each case under
# tests/fixtures/crook-label is a turn's final message, <case>.md, and the label
# it writes, <case>.json, which crook's TestDnbgTurnEndLabels validates
# against its label schema, in CI's crook-contract job.

CROOK_LABEL="$BATS_TEST_DIRNAME/fixtures/crook-label"

fake_hc() {
  mkdir -p "$TMP/hc-bin"
  cat > "$TMP/hc-bin/hc" <<'HC'
#!/usr/bin/env bash
[ "${HC_FAIL:-}" = "$1" ] && exit 1
group=$(cat "$HC_GROUP")
case "$1" in
  ls) printf '%s\n' ${HC_TERMS-t2 t3 m/t3} | jq -Rcn '{machines: [{name: "m"}], terminals: [inputs | {address: .}]}' ;;
  get)
    case "$4" in
      t3) pid=${HC_PID-$group}; ask=${HC_CROOK//\"pid\":4242/\"pid\":$group} ;;
      m/t3) pid=$group; ask= ;;
      *) pid=1; ask= ;;
    esac
    jq -cn --arg a "$4" --arg ask "$ask" --arg pid "$pid" \
      '{address: $a, turn: 6, labels: (if $ask == "" then {} else {"crook": $ask} end),
        foreground: (if $pid == "" then null else {pid: ($pid | tonumber), name: "claude"} end)}' ;;
  label) printf '%s %s' "$4" "$5" > "$HC_LABEL" ;;
esac
HC
  chmod +x "$TMP/hc-bin/hc"
}

stop_payload() {  # <message-file> [agent-id]
  jq -cn --rawfile m "$1" --arg a "${2-}" \
    '{hook_event_name:"Stop", session_id:"s1", stop_hook_active:false, last_assistant_message:$m}
     + (if $a == "" then {} else {agent_id:$a, agent_type:"general-purpose"} end)'
}

session_payload() {  # <source> [agent-id]
  jq -cn --arg s "$1" --arg a "${2-}" \
    '{hook_event_name:"SessionStart", session_id:"s1", source:$s}
     + (if $a == "" then {} else {agent_id:$a, agent_type:"general-purpose"} end)'
}

prompt_payload() {  # <prompt> [agent-id]
  jq -cn --arg p "$1" --arg a "${2-}" \
    '{hook_event_name:"UserPromptSubmit", session_id:"s1", prompt:$p}
     + (if $a == "" then {} else {agent_id:$a, agent_type:"general-purpose"} end)'
}

# The adapter runs as a child of a shell, the harness that runs a hook, which
# records its process group in $TMP/group: the test's own, which the shell does
# not lead, as an agent a wrapper forked does not. RUNNER_OWN_GROUP=1 starts
# that shell in a new group of its own, as Codex's daemon runs, and leaves
# $TMP/group as the test wrote it. HC_TERMINAL_ID names t2, a terminal the hook
# does not run in, which the writer does not read.
run_crook_hook() {  # <payload-file> [check]
  fake_hc
  local runner=(bash -c 'ps -o pgid= -p $$ | tr -d " " > "$1"; shift; "$@"; exit $?' _ "$TMP/group")
  [ -n "${RUNNER_OWN_GROUP:-}" ] \
    && runner=(perl -e 'setpgrp(0, 0); exec @ARGV' -- bash -c 'shift; "$@"; exit $?' _ "$TMP/group")
  run "${runner[@]}" \
    env HC_TERMINAL_ID=t2 XDG_STATE_HOME="$TMP/state" HC_LABEL="$TMP/label" HC_GROUP="$TMP/group" \
    PATH="$TMP/hc-bin:$PATH" HC_FAIL="${HC_FAIL:-}" HC_CROOK="${HC_CROOK-}" \
    ${HC_PID+HC_PID="$HC_PID"} ${HC_TERMS+HC_TERMS="$HC_TERMS"} \
    "$HOOKS/adapters/claude.sh" check "${2:-write-crook-label}" < "$1"
}

turn_end() {  # <message-file> [agent-id]
  stop_payload "$@" > "$TMP/payload.json"
  run_crook_hook "$TMP/payload.json"
}

turn_start() {  # [agent-id]
  prompt_payload "<task-notification>done</task-notification>" "${1-}" > "$TMP/payload.json"
  run_crook_hook "$TMP/payload.json"
}

session_start() {  # <source> [agent-id]
  session_payload "$@" > "$TMP/payload.json"
  run_crook_hook "$TMP/payload.json"
}

# The label written, with the fixtures' pid and time standing for the group's
# and for a time from the last minute.
written_label() {
  cut -d= -f2- "$TMP/label" | jq -c --argjson p "$(cat "$TMP/group")" '
    if .pid == $p then .pid = 4242 else . end
    | if (.time | type) == "number" and .time == (.time | floor) and (now * 1000 - .time) < 60000 and .time <= now * 1000
      then .time = 1766246400000 else . end'
}

@test "turn-end: each closing line writes its label on the terminal, for the turn that ended" {
  local md n=0
  for md in "$CROOK_LABEL"/*.md; do
    rm -f "$TMP/label"
    turn_end "$md"
    [ "$status" -eq 0 ] && [ -z "$output" ]
    [[ "$(cat "$TMP/label")" == "t3 crook="* ]]
    jq -e --slurpfile want "${md%.md}.json" '. == $want[0]' <<<"$(written_label)" >/dev/null || {
      echo "${md##*/} wrote: $(written_label)"
      return 1
    }
    n=$((n + 1))
  done
  # merge, merge-head, question, check, several, done, done-running, none, quoted.
  [ "$n" -eq 9 ]
}

failure_payload() {  # <error> <message>
  jq -cn --arg e "$1" --arg m "$2" \
    '{hook_event_name:"StopFailure", session_id:"s1", error:$e, last_assistant_message:$m}'
}

@test "turn-fail: the usage limit ends the turn with a limited ask; any other error writes nothing" {
  failure_payload rate_limit $'You\'ve hit your limit · resets 3pm (America/Los_Angeles)\n' > "$TMP/payload.json"
  rm -f "$TMP/label"
  HC_CROOK= run_crook_hook "$TMP/payload.json"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  # crook's TestDnbgTurnEndLabels validates the fixture against its schema.
  jq -e --slurpfile want "$CROOK_LABEL/limited.json" '. == $want[0]' <<<"$(written_label)" >/dev/null
  # The turn the label started ends; with no start seen, the next one does.
  HC_CROOK='{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":4,"ended":false,"asks":[]}' run_crook_hook "$TMP/payload.json"
  [ "$(written_label | jq -c '[.turn, .ended]')" = '[4,true]' ]
  HC_CROOK='{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":4,"ended":true,"asks":[]}' run_crook_hook "$TMP/payload.json"
  [ "$(written_label | jq -c '[.turn, .ended]')" = '[5,true]' ]
  failure_payload server_error 'API Error: 500' > "$TMP/payload.json"
  rm -f "$TMP/label"
  run_crook_hook "$TMP/payload.json"
  [ "$status" -eq 0 ] && [ ! -e "$TMP/label" ]
}

@test "turn-end: a Done line ends with a done ask only when nothing runs, with the PR it names" {
  [ "$(asks_of '**Done:** nothing is running; this session can be closed. Merged https://github.com/o/r/pull/7.')" = \
    '[{"kind":"done","text":"nothing is running; this session can be closed. Merged https://github.com/o/r/pull/7.","subject":"https://github.com/o/r/pull/7"}]' ]
  [ "$(asks_of '**Done:** the watcher runs until https://github.com/o/r/pull/7 merges.')" = '[]' ]
}

asks_of() {  # <message> -> the asks the hook writes for it, compact
  printf '%b' "$1" > "$TMP/msg.md"
  rm -f "$TMP/label"
  turn_end "$TMP/msg.md"
  [ "$status" -eq 0 ] && cut -d= -f2- "$TMP/label" | jq -c .asks
}

@test "turn-end: a list beneath the line splits into asks; one after an inline action does not" {
  [ "$(asks_of '**Your move:** merge https://github.com/a/b/pull/1.\n\nNotes:\n- foo')" = \
    '[{"kind":"check","text":"merge https://github.com/a/b/pull/1.","subject":"https://github.com/a/b/pull/1"}]' ]
  [ "$(asks_of '**Your move:**\n\n  + do a\n  + do b\n\nThen I will wait.')" = \
    '[{"kind":"check","text":"do a"},{"kind":"check","text":"do b"}]' ]
  [ "$(asks_of '**Your move:**\n1) do a\n2) say which')" = \
    '[{"kind":"check","text":"do a"},{"kind":"question","text":"say which"}]' ]
}

@test "turn-end: a tilde fence is a command, and a fence closes only on its own delimiter" {
  [ "$(asks_of '**Your move:** merge\n\n~~~\ngh pr merge 1\n~~~')" = \
    '[{"kind":"merge","text":"merge","command":"gh pr merge 1"}]' ]
  [ "$(asks_of '**Your move:** run it\n\n```\necho ~~~\n```\nlater')" = \
    '[{"kind":"check","text":"run it","command":"echo ~~~"}]' ]
  [ "$(asks_of '**Your move:** run `gh pr merge`')" = '[{"kind":"merge","text":"run `gh pr merge`"}]' ]
}

@test "turn-end: a merge ask's subject is the PR its command merges, else the first PR URL" {
  # The text names another PR first; the command names the one to merge.
  [ "$(asks_of '**Your move:** https://github.com/o/r/pull/4 merged; now merge https://github.com/o/r/pull/5:\n\n```\ngh pr merge 5 --repo o/r --squash\n```' | jq -r '.[0].subject')" = \
    https://github.com/o/r/pull/5 ]
  # A code span in the text is the command when there is no fenced block.
  [ "$(asks_of '**Your move:** after https://github.com/o/r/pull/4, run `gh pr merge 6 --repo o/s.x --auto`' | jq -r '.[0].subject')" = \
    https://github.com/o/s.x/pull/6 ]
  # A merge command without --repo leaves the first PR URL.
  [ "$(asks_of '**Your move:** merge https://github.com/o/r/pull/4\n\n```\ngh pr merge 4 --squash\n```' | jq -r '.[0].subject')" = \
    https://github.com/o/r/pull/4 ]
  # Any other ask keeps the first PR URL, whatever its command.
  [ "$(asks_of '**Your move:** check https://github.com/o/r/pull/4 before gh pr merge 5 --repo o/r' | jq -c '.[0] | [.kind, .subject]')" = \
    '["check","https://github.com/o/r/pull/4"]' ]
}

@test "turn-end: a merge ask's head is the SHA its command pins, and only its command's" {
  local h=0123456789abcdef0123456789abcdef01234567
  [ "$(asks_of "**Your move:** merge\\n\\n\`\`\`\\ngh pr merge 5 --repo o/r --squash --match-head-commit $h\\n\`\`\`" | jq -r '.[0].head')" = "$h" ]
  # A pin in the text alone, a SHA not 40 lowercase hex, or an ask that is not a merge: no head.
  [ "$(asks_of "**Your move:** run \`gh pr merge 5 --repo o/r --match-head-commit $h\`" | jq -c '[.[0].kind, .[0].head]')" = '["merge",null]' ]
  [ "$(asks_of "**Your move:** merge\\n\\n\`\`\`\\ngh pr merge 5 --repo o/r --match-head-commit 0123456789ABCDEF0123456789ABCDEF01234567\\n\`\`\`" | jq -r '.[0].head')" = null ]
  [ "$(asks_of "**Your move:** merge\\n\\n\`\`\`\\ngh pr merge 5 --repo o/r --match-head-commit ${h}0\\n\`\`\`" | jq -r '.[0].head')" = null ]
  [ "$(asks_of "**Your move:** check it\\n\\n\`\`\`\\ngit log --match-head-commit $h\\n\`\`\`" | jq -c '[.[0].kind, .[0].head]')" = '["check",null]' ]
}

@test "turn-end: ends the turn the label started, or the next one when it saw no start" {
  HC_CROOK='{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":4,"ended":false,"asks":[]}' turn_end "$CROOK_LABEL/merge.md"
  [ "$(written_label | jq -c '[.turn, .ended, (.asks | length)]')" = '[4,true,1]' ]
  HC_CROOK='{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":5,"ended":true,"asks":[]}' turn_end "$CROOK_LABEL/merge.md"
  [ "$(written_label | jq -c '[.turn, .ended, (.asks | length)]')" = '[6,true,1]' ]
  HC_CROOK= turn_end "$CROOK_LABEL/merge.md"
  [ "$(written_label | jq -c '[.turn, .ended, (.asks | length)]')" = '[1,true,1]' ]
  # Another agent's started turn is not this one's: its end is the next turn.
  HC_CROOK='{"version":4,"writer":"dnbg","time":1766246400000,"pid":99,"turn":4,"ended":false,"asks":[]}' turn_end "$CROOK_LABEL/merge.md"
  [ "$(written_label | jq -c '[.turn, .ended, .pid]')" = '[5,true,4242]' ]
  # A label in Herdr's count, or one that is not a label at all, starts the count again.
  local ask
  for ask in '{"version":4,"writer":"dnbg","time":1766246400000,"turn":7,"asks":[]}' '{' 5 '[]' '"x"' \
    '{"version":4,"writer":"dnbg","time":1766246400000,"turn":2.5,"ended":true,"asks":[]}' \
    '{"version":1,"writer":"dnbg","turn":4,"ended":true,"asks":[]}' \
    '{"version":3,"writer":"dnbg","pid":4242,"turn":4,"ended":true,"asks":[]}' \
    '{"version":4,"writer":"","time":1766246400000,"turn":4,"ended":true,"asks":[]}' \
    '{"version":4,"writer":"dnbg","time":1766246400000,"turn":4,"ended":true}'; do
    HC_CROOK=$ask turn_end "$CROOK_LABEL/none.md"
    [ "$status" -eq 0 ] && [ "$(written_label | jq -c '[.turn, .ended]')" = '[1,true]' ]
  done
  # A turn written as 3.0 or 3e0 is the integer 3, as the schema reads it.
  for ask in '{"version":4,"writer":"x","time":1766246400000,"turn":3.0,"ended":true,"asks":[]}' \
    '{"version":4,"writer":"x","time":1766246400000,"turn":3e0,"ended":false,"asks":[]}'; do
    HC_CROOK=$ask turn_start
    [ "$status" -eq 0 ] && [ "$(written_label | jq -c '[.turn, .ended]')" = '[4,false]' ]
  done
}

@test "the label goes on the terminal whose foreground group ran the hook, with its pid, and nowhere else" {
  turn_end "$CROOK_LABEL/merge.md"
  [ "$status" -eq 0 ] && [[ "$(cat "$TMP/label")" == "t3 crook="* ]]
  [ "$(cut -d= -f2- "$TMP/label" | jq .pid)" = "$(cat "$TMP/group")" ]
  turn_start
  [[ "$(cat "$TMP/label")" == "t3 crook="* ]] && [ "$(written_label | jq .pid)" = 4242 ]
  session_start startup
  [[ "$(cat "$TMP/label")" == "t3 crook="* ]] && [ "$(written_label | jq .pid)" = 4242 ]
  # No local terminal's foreground group ran it: not t2, which HC_TERMINAL_ID
  # names, nor m/t3, another machine's terminal with the same pid.
  local pid
  for pid in 31337 '' 0 1.5 '"7"' 2147483648; do
    rm -f "$TMP/label"
    HC_PID=$pid turn_end "$CROOK_LABEL/merge.md"
    [ "$status" -eq 0 ] && [ -z "$output" ] && [ ! -e "$TMP/label" ]
  done
}

@test "a hook run from a process group of its own, as Codex's daemon runs them, writes nothing" {
  local event
  for event in turn_start turn_end session_start; do
    ps -o pgid= -p "$BASHPID" | tr -d ' ' > "$TMP/group"
    rm -f "$TMP/label"
    case "$event" in
      turn_end) RUNNER_OWN_GROUP=1 turn_end "$CROOK_LABEL/merge.md" ;;
      session_start) RUNNER_OWN_GROUP=1 session_start startup ;;
      *) RUNNER_OWN_GROUP=1 turn_start ;;
    esac
    [ "$status" -eq 0 ] && [ -z "$output" ] && [ ! -e "$TMP/label" ]
  done
}

@test "a hook group that is not a pid matches no terminal, even one reporting that value" {
  fake_hc
  echo 1 > "$TMP/group"
  local group pid
  for group in '' 0 007 -7 7x ' 7'; do
    pid=${group//[!0-9]/}; pid=$((10#${pid:-0}))
    rm -f "$TMP/label"
    run env DNBG_HOOK_EVENT=turn-start DNBG_HOOK_DISPATCHED=0 DNBG_HOOK_GROUP="$group" \
      HC_LABEL="$TMP/label" HC_GROUP="$TMP/group" HC_PID="$pid" PATH="$TMP/hc-bin:$PATH" \
      "$HOOKS/checks/write-crook-label.sh"
    [ "$status" -eq 0 ] && [ -z "$output" ] && [ ! -e "$TMP/label" ]
  done
  # The same run with a pid does write, so the cases above are the guard's.
  run env DNBG_HOOK_EVENT=turn-start DNBG_HOOK_DISPATCHED=0 DNBG_HOOK_GROUP=7 \
    HC_LABEL="$TMP/label" HC_GROUP="$TMP/group" HC_PID=7 PATH="$TMP/hc-bin:$PATH" \
    "$HOOKS/checks/write-crook-label.sh"
  [ "$status" -eq 0 ] && [[ "$(cat "$TMP/label")" == "t3 crook="* ]]
}

@test "turn-start: starts the next turn, with no asks" {
  HC_CROOK="$(jq -c . "$CROOK_LABEL/merge.json" | jq -c '.turn = 5')" turn_start
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [[ "$(cat "$TMP/label")" == "t3 crook="* ]]
  [ "$(written_label)" = '{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":6,"ended":false,"asks":[]}' ]
  # A turn the label says started, but never ended, is passed over too.
  HC_CROOK='{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":6,"ended":false,"asks":[]}' turn_start
  [ "$(written_label)" = '{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":7,"ended":false,"asks":[]}' ]
  # With no valid label, its count starts at 0.
  HC_CROOK= turn_start
  [ "$(written_label)" = '{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":1,"ended":false,"asks":[]}' ]
}

@test "session-start: a new or cleared session ends a turn of its own, with no asks" {
  local source
  for source in startup clear; do
    HC_CROOK="$(jq -c '.turn = 5' "$CROOK_LABEL/merge.json")" session_start "$source"
    [ "$status" -eq 0 ] && [ -z "$output" ]
    [ "$(written_label)" = '{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":6,"ended":true,"asks":[]}' ]
    HC_CROOK= session_start "$source"
    [ "$(written_label)" = '{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":1,"ended":true,"asks":[]}' ]
  done
}

@test "session-start: a resumed or compacted session writes nothing" {
  local source
  for source in resume compact; do
    rm -f "$TMP/label"
    HC_CROOK="$(jq -c '.turn = 5' "$CROOK_LABEL/merge.json")" session_start "$source"
    [ "$status" -eq 0 ] && [ -z "$output" ]
    [ ! -e "$TMP/label" ]
  done
}

# write-crook-prompt: the question tool's pre-tool hook. payload.json under
# tests/fixtures/crook-prompt is what Claude Code 2.1.345 gave a hook on
# AskUserQuestion, with its paths and ids replaced, and label.json the label
# it writes on a terminal with none, which crook's TestDnbgPromptLabel
# validates.
CROOK_PROMPT="$BATS_TEST_DIRNAME/fixtures/crook-prompt"

ask_prompt() {  # [jq filter on the payload]
  jq -c "${1:-.}" "$CROOK_PROMPT/payload.json" > "$TMP/payload.json"
  run_crook_hook "$TMP/payload.json" write-crook-prompt
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "prompt: writes the questions and the call's id of each prompt, a single one's included, in place of the last" {
  ask_prompt
  [[ "$(cat "$TMP/label")" == "t3 crook="* ]]
  jq -e --slurpfile want "$CROOK_PROMPT/label.json" '. == $want[0]' <<<"$(written_label)"
  ask_prompt '.tool_input.questions |= .[:1] | .tool_use_id = "toolu_02"'
  [ "$(written_label | jq -c '[.prompt.id, .prompt.questions[].text]')" = '["toolu_02","Which colour?"]' ]
}

@test "prompt: writes the agent's own label back as it stands, with the prompt in place of any earlier one" {
  local started='{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":4,"ended":false,"asks":[],"prompt":{"id":"toolu_00","questions":[{"text":"Old?","header":"","options":[],"multiSelect":false,"preview":false}]}}'
  HC_CROOK=$started ask_prompt
  [ "$(written_label | jq -c '[.turn, .ended, .asks, .prompt.id]')" = '[4,false,[],"toolu_01Ji5ffsJxUe6PiJp8jKwGQg"]' ]
  HC_CROOK="$(jq -c '.turn = 7' "$CROOK_LABEL/merge.json")" ask_prompt
  [ "$(written_label | jq -c 'del(.prompt)')" = "$(jq -c '.turn = 7' "$CROOK_LABEL/merge.json")" ]
}

@test "prompt: on another agent's label, or one not valid, it writes a turn start with the prompt" {
  HC_CROOK='{"version":4,"writer":"dnbg","time":1766246400000,"pid":99,"turn":4,"ended":false,"asks":[{"kind":"check","text":"t"}]}' ask_prompt
  [ "$(written_label | jq -c '[.turn, .ended, .asks, .pid, (.prompt | has("questions"))]')" = '[5,false,[],4242,true]' ]
  local ask
  for ask in '{' '{"version":1,"writer":"dnbg","pid":4242,"turn":4,"ended":false,"asks":[]}'; do
    HC_CROOK=$ask ask_prompt
    [ "$(written_label | jq -c '[.turn, .ended, .asks, .pid, (.prompt | has("questions"))]')" = '[1,false,[],4242,true]' ]
  done
}

@test "turn-start and turn-end: write no prompt, so a turn's prompt ends with it" {
  local started
  started="$(jq -c '.prompt' "$CROOK_PROMPT/label.json" | jq -c '{version:4,writer:"dnbg",time:1766246400000,pid:4242,turn:4,ended:false,asks:[],prompt:.}')"
  HC_CROOK=$started turn_end "$CROOK_LABEL/merge.md"
  [ "$(written_label | jq -c '[.turn, .ended, has("prompt")]')" = '[4,true,false]' ]
  HC_CROOK=$started turn_start
  [ "$(written_label | jq -c '[.turn, .ended, has("prompt")]')" = '[5,false,false]' ]
}

@test "prompt: says when any of a question's options has a preview" {
  ask_prompt '.tool_input.questions[1].options[1].preview = "+-+-+"'
  [ "$(written_label | jq -c '[.prompt.questions[].preview]')" = '[false,true,false]' ]
}

@test "prompt: whatever fails, the question is asked and no label is written" {
  local filter
  for filter in 'del(.tool_input)' '.tool_input.questions = "x"' '.tool_input.questions[0].options = null' \
    'del(.tool_use_id)' '.tool_use_id = "a:b"' '. + {agent_id: "a1", agent_type: "general-purpose"}'; do
    ask_prompt "$filter"
    [ ! -e "$TMP/label" ]
  done
  HC_FAIL=ls ask_prompt
  HC_FAIL=get ask_prompt
  HC_FAIL=label ask_prompt
  HC_PID=31337 ask_prompt
  [ ! -e "$TMP/label" ]
}

@test "only Claude Code's hook config writes the prompt" {
  [ "$(grep -rl write-crook-prompt "$HOOKS/claude-hooks.json" "$HOOKS/codex-hooks.json" "$HOOKS/../hooks.json" \
    "$BATS_TEST_DIRNAME/../opencode/hooks.json")" = "$HOOKS/claude-hooks.json" ]
}

@test "turn-end: a line saying nothing is owed has no asks" {
  local line
  for line in '**Your move:** nothing' '**Your move:** None.' '**Your move:** NOTHING!'; do
    [ "$(asks_of "$line")" = '[]' ]
  done
  [ "$(asks_of '**Your move:** nothing more than a look at https://github.com/o/r/pull/4' | jq length)" = 1 ]
}

@test "turn-end and turn-start: outside Herdr the hook writes nothing" {
  HC_TERMS= turn_end "$CROOK_LABEL/merge.md"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ ! -e "$TMP/label" ]
  HC_TERMS= turn_start
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ ! -e "$TMP/label" ]
}

@test "turn-end, turn-start and session-start: in a dispatched agent the hook writes nothing" {
  turn_end "$CROOK_LABEL/merge.md" a1
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ ! -e "$TMP/label" ]
  turn_start a1
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ ! -e "$TMP/label" ]
  session_start startup a1
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ ! -e "$TMP/label" ]
}

@test "turn-end and turn-start: a failing hc lets the turn end and the prompt in" {
  HC_FAIL=get turn_end "$CROOK_LABEL/merge.md"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ ! -e "$TMP/label" ]
  HC_FAIL=label turn_end "$CROOK_LABEL/merge.md"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  HC_FAIL=get turn_start
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ ! -e "$TMP/label" ]
  HC_FAIL=label turn_start
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "turn-end: with no final message the label is an empty list" {
  : > "$TMP/empty.md"
  turn_end "$TMP/empty.md"
  [ "$status" -eq 0 ]
  [ "$(written_label)" = '{"version":4,"writer":"dnbg","time":1766246400000,"pid":4242,"turn":1,"ended":true,"asks":[]}' ]
}

@test "the adapter runs a check on Stop as turn-end, with the final message, on UserPromptSubmit as turn-start, and on SessionStart as session-start, with its source" {
  mkdir -p "$TMP/hooks/checks" "$TMP/hooks/adapters"
  cp "$HOOKS/adapters/claude.sh" "$TMP/hooks/adapters/"
  ln -s "$HOOKS/../scripts" "$TMP/scripts"
  printf '#!/usr/bin/env bash\nprintf "%%s|%%s|%%s|%%s" "$DNBG_HOOK_EVENT" "$DNBG_HOOK_DISPATCHED" "$DNBG_HOOK_SOURCE" "$DNBG_HOOK_MESSAGE" > "%s"\n' \
    "$TMP/seen" > "$TMP/hooks/checks/spy.sh"
  chmod +x "$TMP/hooks/checks/spy.sh"
  printf 'Done.\n\n**Done:** nothing is running; this session can be closed.\n' > "$TMP/msg.md"
  XDG_STATE_HOME="$TMP/state" run "$TMP/hooks/adapters/claude.sh" check spy <<<"$(stop_payload "$TMP/msg.md")"
  [ "$status" -eq 0 ]
  [ "$(cat "$TMP/seen")" = "turn-end|0||$(cat "$TMP/msg.md")" ]
  XDG_STATE_HOME="$TMP/state" run "$TMP/hooks/adapters/claude.sh" check spy <<<"$(prompt_payload "next")"
  [ "$status" -eq 0 ]
  [ "$(cat "$TMP/seen")" = "turn-start|0||" ]
  XDG_STATE_HOME="$TMP/state" run "$TMP/hooks/adapters/claude.sh" check spy <<<"$(session_payload clear)"
  [ "$status" -eq 0 ]
  [ "$(cat "$TMP/seen")" = "session-start|0|clear|" ]
}

# --- missing dependencies: the gates must fail open --------------------------
#
# Exit 2 is the *only* status that blocks; Claude Code classes any other
# non-zero as a non-blocking error and lets the tool call through. So what these
# assert is "not 2", not "0": the adapter finding no fields to read, because
# its `jq` could not run, and exiting 1 — a hook error Claude Code does not
# block on — is a fail-open, and is the designed behavior. `run -1` states that
# expected status.
#
# Making the gates fail closed instead is not an option, and these tests are
# what stop someone "fixing" it that way. A gate learns which repo an edit
# targets by parsing its payload, so with no parser it cannot distinguish a
# covered repo from any other — the only reachable "closed" is blocking every
# Edit/Write on the machine, in projects the operator never listed. The
# session-start warning in inject-rules.sh covers the silence instead; see
# tests/inject-rules.bats.

# A PATH lacking jq but carrying what the hooks otherwise need. `command -v`
# cannot be shadowed into failing, so absence has to be built rather than faked.
path_without_jq() {
  STUB="$TMP/bin"
  mkdir -p "$STUB"
  local bin src
  for bin in bash cat dirname git sed tr grep head printf; do
    src="$(command -v "$bin")" || continue
    ln -sf "$src" "$STUB/$bin"
  done
}

# These cannot use run_hook: stripping the environment is the whole point, so the
# hook has to be reached through `env -i`. The payload still travels as a value —
# an env var `env` hands over intact — rather than interpolated into a command.
run_hook_without_jq() {  # <hook-script> <payload>
  path_without_jq
  run -1 env -i PATH="$STUB" HOME="$TMP" DNBG_WORKFLOW_OWNERS=acme-corp \
    HOOK="$HOOKS/adapters/claude.sh" NAME="${1%.sh}" PAYLOAD="$2" bash -c 'printf "%s" "$PAYLOAD" | "$HOOK" check "$NAME"'
}

@test "with jq missing, an edit in a covered repo is not blocked" {
  run_hook_without_jq check-worktree.sh "$(edit_payload "$REPO/tracked.txt")"
  [ "$status" -ne 2 ]
}

@test "with jq missing, an edit in an unrelated repo is not blocked" {
  # The blast-radius half. A user who installed this at user scope must not find
  # every project on the machine uneditable because one binary is absent.
  echo loose > "$TMP/loose.txt"
  run_hook_without_jq check-worktree.sh "$(edit_payload "$TMP/loose.txt")"
  [ "$status" -ne 2 ]
}

@test "with jq missing, gh issue create is not blocked" {
  run_hook_without_jq check-issue-create.sh "$(bash_payload 'gh issue create --title x')"
  [ "$status" -ne 2 ]
}

@test "with jq missing, write-retrospective.sh is not blocked" {
  run_hook_without_jq check-retrospectives.sh "$(bash_payload '"/p/write-retrospective.sh" --begin')"
  [ "$status" -ne 2 ]
}

@test "with jq missing, the turn-end hook does not keep the turn going" {
  printf '**Your move:** merge.\n' > "$TMP/msg.md"
  run_hook_without_jq write-crook-label.sh "$(stop_payload "$TMP/msg.md")"
  [ "$status" -ne 2 ]
}

@test "with jq missing, the turn-start hook does not refuse the prompt" {
  run_hook_without_jq write-crook-label.sh "$(prompt_payload next)"
  [ "$status" -ne 2 ]
}

@test "with jq missing, the prompt hook does not block the question" {
  run_hook_without_jq write-crook-prompt.sh "$(cat "$CROOK_PROMPT/payload.json")"
  [ "$status" -ne 2 ]
}

@test "with jq missing, a picker is not blocked" {
  run_hook_without_jq check-picker-notify.sh "$(picker_payload PreToolUse AskUserQuestion)"
  [ "$status" -ne 2 ]
}

# --- the harness-neutral cores and Claude's adapter --------------------------
#
# A core reads DNBG_HOOK_* and exits 0 to allow or DNBG_DENY with the reason on
# stdout; the adapter is what turns that into Claude's exit 2 and stderr.

core() {  # <check> <capability> [command]
  local DNBG_WORKFLOW_OWNERS=acme-corp
  export DNBG_WORKFLOW_OWNERS
  run env DNBG_HOOK_EVENT=pre-tool DNBG_HOOK_CAPABILITY="$2" DNBG_HOOK_COMMAND="${3-}" \
    DNBG_HOOK_FILE="$REPO/tracked.txt" DNBG_HOOK_CWD="$REPO" DNBG_HOOK_SESSION=s1 \
    DNBG_HOOK_DISPATCHED=0 "$HOOKS/checks/$1.sh"
}

@test "a core denies with exit 10 and the reason on stdout, and allows with 0 and nothing" {
  core check-worktree file-edit
  [ "$status" -eq 10 ] && [[ "$output" == "BLOCKED by dnbg-workflow:check-worktree"* ]]
  core check-issue-create shell 'gh issue create --title x'
  [ "$status" -eq 10 ] && [[ "$output" == "BLOCKED by dnbg-workflow:check-issue-create"* ]]
  core check-retrospectives shell '"/p/write-retrospective.sh" --begin'
  [ "$status" -eq 10 ] && [[ "$output" == "BLOCKED by dnbg-workflow:check-retrospectives"* ]]
  core check-issue-create shell 'ls'
  [ "$status" -eq 0 ] && [ -z "$output" ]
  core check-worktree shell
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "the adapter blocks a denial with exit 2 and the reason on stderr only" {
  printf '%s' "$(bash_payload 'gh issue create --title x')" > "$TMP/payload.json"
  DNBG_WORKFLOW_OWNERS=acme-corp "$HOOKS/adapters/claude.sh" check check-issue-create \
    < "$TMP/payload.json" > "$TMP/out" 2> "$TMP/err" && status=0 || status=$?
  [ "$status" -eq 2 ]
  [ ! -s "$TMP/out" ]
  grep -q 'BLOCKED by dnbg-workflow:check-issue-create' "$TMP/err"
}

@test "the adapter does not block when a core fails" {
  mkdir -p "$TMP/hooks/checks" "$TMP/hooks/adapters"
  cp "$HOOKS/adapters/claude.sh" "$TMP/hooks/adapters/"
  ln -s "$HOOKS/../scripts" "$TMP/scripts"
  printf '#!/usr/bin/env bash\necho broken; exit 3\n' > "$TMP/hooks/checks/broken.sh"
  chmod +x "$TMP/hooks/checks/broken.sh"
  run "$TMP/hooks/adapters/claude.sh" check broken <<<'{"tool_name":"Bash"}'
  [ "$status" -eq 1 ]
}

@test "the shell hook records one unclaimed run of the command it was shown" {
  export XDG_STATE_HOME="$TMP/state"
  run_hook record-call.sh "$(bash_payload $'echo "it\'s"\nls' | jq -c '. + {hook_event_name:"PreToolUse", session_id:"s1"}')"
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ "$(find "$TMP/state/dnbg-plugins/claude/s1/calls" -name 'run.*' | wc -l | tr -d ' ')" -eq 1 ]
  [ -e "$TMP/state/dnbg-plugins/claude/s1/hooks/record-call" ]
}

@test "the committed hook configs are the ones generated from the hook list" {
  run "$BATS_TEST_DIRNAME/../scripts/dev/gen-hooks.sh" --check
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "a harness's hook config runs the crook writer at a session start only where it tells the sources apart" {
  [ "$(jq -c '[.hooks.SessionStart[] | select(.hooks[].command | endswith("check write-crook-label")) | .matcher]' \
    "$HOOKS/claude-hooks.json")" = '["startup","clear"]' ]
  [ "$(jq '[.[] | select(.event == "session-start" and .check == "write-crook-label")] | length' \
    "$BATS_TEST_DIRNAME/../opencode/hooks.json")" = 0 ]
  [ "$(jq '[.["dnbg-workflow"].SessionStart[]?.command | select(contains("write-crook-label"))] | length' \
    "$HOOKS/../hooks.json")" = 0 ]
}

@test "claude-hooks.json runs every hook through Claude's adapter" {
  run jq -r '.hooks[][].hooks[].command' "$HOOKS/claude-hooks.json"
  [ "$status" -eq 0 ]
  while IFS= read -r c; do
    [[ "$c" == '"${CLAUDE_PLUGIN_ROOT}"/hooks/adapters/claude.sh '* ]]
  done <<<"$output"
}
