#!/usr/bin/env bats
#
# Tests for the shepherd's start-up. Each runs against a real checkout whose
# `origin` is git@github.com:acme/r.git. `gh` is stubbed: the PR and each issue
# come from files the test writes, and the claim's writes are recorded. No role
# is configured, so the author falls back to the operator.

bats_require_minimum_version 1.5.0

START="${BATS_TEST_DIRNAME}/../dnbg-workflow/scripts/shepherd-start.sh"
SHA=1111111111111111111111111111111111111111
PR_URL=https://github.com/acme/r/pull/7
ISSUE=https://github.com/acme/r/issues/5
READY=2026-08-01T05:00:00Z

load trace-dir
load clock
# The printed line is run, which starts a watch; see tests/reap.bash.
load reap

load live-hooks

setup() {
  contain_traces
  local v
  for v in $(compgen -v DNBG_); do unset "$v"; done
  unset GH_TOKEN GITHUB_TOKEN
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"; mkdir -p "$XDG_CONFIG_HOME"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
  export CLAUDE_CODE_SESSION_ID=aaaaaaaa-1111
  # The hooks ran for the call, so the entry scripts' liveness check passes.
  live_hooks_setup "$CLAUDE_CODE_SESSION_ID"
  SCRIPTS=$(cd "$(dirname "$START")" && pwd)
  setup_clock
  STUB="$BATS_TEST_TMPDIR/bin"; mkdir -p "$STUB"
  export CALLS="$BATS_TEST_TMPDIR/calls"; : > "$CALLS"
  export PR_JSON="$BATS_TEST_TMPDIR/pr.json" ISSUE_DIR="$BATS_TEST_TMPDIR" STATE_JSON="$BATS_TEST_TMPDIR/state.json"
  cat > "$STUB/gh" <<'STUB_EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CALLS"
case "$*" in
  "api user"*)          echo operator ;;
  *closingIssuesReferences*) cat "$PR_JSON" ;;
  *reviewThreads*)      echo '{"data":{"repository":{"pullRequest":{"reviewThreads":{"nodes":[]}}}}}' ;;
  *"issue(number:"*)    n=${*: -1}; cat "$ISSUE_DIR/issue-${n#n=}.json" ;;
  "label create"*|"issue edit"*) ;;
  "issue comment"*)     [ ! -e "$ISSUE_DIR/fail-claim" ] || exit 1; echo https://github.com/acme/r/issues/5#issuecomment-1 ;;
  *"--json state,isDraft"*) cat "$STATE_JSON" ;;
  *"--json headRefOid,reviews"*) jq '. + {commits: []}' "$STATE_JSON" ;;
  *pulls/*comments*)    echo '[]' ;;
  *) exit 1 ;;
esac
STUB_EOF
  chmod +x "$STUB/gh"
  export PATH="$STUB:$PATH"

  CHECKOUT=$(cd "$BATS_TEST_TMPDIR" && pwd -P)/r
  git init -q -b main "$CHECKOUT"
  git -C "$CHECKOUT" remote add origin git@github.com:acme/r.git
  git -C "$CHECKOUT" commit -q --allow-empty -m base
  git -C "$CHECKOUT" branch feature
  pr "$(event ReadyForReviewEvent "$READY")" "$ISSUE"
  claimed 5 aaaaaaaa
}

event() { printf '[{"__typename":"%s","createdAt":"%s"}]' "$1" "$2"; }

pr() {  # <timeline nodes> [<closed issue URL>…]
  local t=$1; shift
  jq -n --arg h "$SHA" --argjson t "$t" --argjson d "${DRAFT:-false}" \
    '{data: {repository: {pullRequest: {headRefOid: $h, headRefName: "feature", isDraft: $d,
       createdAt: "2026-08-01T00:00:00Z", timelineItems: {nodes: $t},
       closingIssuesReferences: {nodes: ($ARGS.positional | map({url: .}))}}}}}' --args "$@" > "$PR_JSON"
}

issue() {  # <n> <assignee nodes> <comment body>
  jq -n --argjson a "$2" --arg b "$3" \
    '{data: {repository: {issue: {assignees: {nodes: $a}, labels: {nodes: []},
       comments: {nodes: [{body: $b, createdAt: "2026-08-01T00:00:00Z"}]}}}}}' > "$ISSUE_DIR/issue-$1.json"
}
claimed() { issue "$1" '[{"login":"operator"}]' "Claimed by an agent session ($2).${3:-}"; }
handed()  { claimed "$1" bbbbbbbb $'\nHanded over by an agent session (bbbbbbbb).'; }

start() {  # [<flag>…], from $FROM or the checkout
  run --separate-stderr bash -c 'cd "$1" && shift && "$@"' _ "${FROM:-$CHECKOUT}" \
    "$START" --pr=$PR_URL --round-dir="/d/it's" "$@"
  [ "$status" -eq 0 ]
}

arm() {  # <since>
  printf '"%s/watch-pr.sh" acme/r 7 %s %s "" --role=author --round-dir=%s --last-verdict=' \
    "$SCRIPTS" "$SHA" "$1" "'/d/it'\\''s'"
}

wrote() { grep -qE '^(issue (edit|comment)|label create)' "$CALLS"; }

# --- the claim ------------------------------------------------------------------

@test "an issue this session holds passes, and nothing is written" {
  start
  [ "$output" = "$(printf '%s\n' "── arm ──" "$(arm "$READY")" "result=OK claim=own worktree=none head=$SHA")" ]
  ! wrote || false
}

@test "an issue handed over is claimed, with the stamp and label passed on" {
  handed 5
  start --stamp=2026.12.1 --label=assigned:mine
  [ "${lines[-1]}" = "result=OK claim=claimed worktree=none head=$SHA" ]
  grep -q '^issue edit 5 --repo acme/r --add-assignee operator --add-label assigned:mine' "$CALLS"
  grep -q 'Claimed by an agent session (aaaaaaaa)' "$CALLS"
  grep -qF '<!-- dnbg-workflow 2026.12.1 -->' "$CALLS"
}

@test "an issue another session holds stops, with the claim line and no watch call" {
  claimed 5 bbbbbbbb
  start
  [ "$output" = "result=STOP claim=result=FOREIGN claim=bbbbbbbb at=2026-08-01T00:00:00Z handed_over=0 assignees=operator labels=none operator=operator" ]
  [[ $stderr == *"the claim on $ISSUE is not settled"* ]]
  ! wrote || false
}

@test "an unclaimed issue, or one that cannot be read, stops" {
  issue 5 '[]' hello
  start
  [ "$output" = "result=STOP claim=result=UNCLAIMED claim=none at=none" ]
  rm "$ISSUE_DIR/issue-5.json"
  start
  [[ $output == "result=STOP claim=result=ERROR reason=issue-query "* ]]
  ! wrote || false
}

@test "a handed-over claim that cannot be written stops" {
  handed 5; touch "$ISSUE_DIR/fail-claim"
  start
  [[ $output == "result=STOP claim=result=ERROR reason=claim-write "* ]]
}

@test "a PR that closes no issue claims none, and --issue names one for it" {
  pr "$(event ReadyForReviewEvent "$READY")"
  start
  [ "${lines[-1]}" = "result=OK claim=none worktree=none head=$SHA" ]
  ! grep -q 'issue(number:' "$CALLS" || false
  start --issue=$ISSUE
  [ "${lines[-1]}" = "result=OK claim=own worktree=none head=$SHA" ]
}

@test "with several issues, one that is not settled stops before any is claimed" {
  pr "$(event ReadyForReviewEvent "$READY")" "$ISSUE" https://github.com/acme/r/issues/6
  handed 5; claimed 6 cccccccc
  start
  [[ $output == "result=STOP claim=result=FOREIGN claim=cccccccc "* ]]
  [[ $stderr == *"issues/6 is not settled"* ]]
  ! wrote || false
  claimed 6 aaaaaaaa
  start
  [ "${lines[-1]}" = "result=OK claim=claimed worktree=none head=$SHA" ]
}

# --- the worktree ---------------------------------------------------------------

@test "the worktree on the PR's branch is found from any worktree and gets the push credential" {
  local wt="$BATS_TEST_TMPDIR/elsewhere/my feature"
  git -C "$CHECKOUT" worktree add -q "$wt" feature
  git -C "$CHECKOUT" worktree add -q "$CHECKOUT/.worktrees/other" -b other
  wt=$(cd "$wt" && pwd -P)
  FROM="$CHECKOUT/.worktrees/other" start
  [ "${lines[-1]}" = "result=OK claim=own worktree=$wt head=$SHA" ]
  [[ $(git -C "$wt" config --worktree --get-all credential.helper) == *git-credential-as-role.sh*author ]]
  ! git -C "$CHECKOUT/.worktrees/other" config --worktree --get-all credential.helper || false
}

@test "a worktree whose directory is gone, and the branch in the main checkout, are none" {
  git -C "$CHECKOUT" worktree add -q "$BATS_TEST_TMPDIR/gone" feature
  rm -r "$BATS_TEST_TMPDIR/gone"
  start
  [[ ${lines[-1]} == *" worktree=none "* ]]
  git -C "$CHECKOUT" worktree prune
  git -C "$CHECKOUT" switch -q feature
  start
  [[ ${lines[-1]} == *" worktree=none "* ]]
}

@test "a refused credential install is an error with the install's reason, and no watch call" {
  git -C "$CHECKOUT" worktree add -q "$BATS_TEST_TMPDIR/wt" feature
  git -C "$CHECKOUT" config remote.origin.pushurl git@github.com:acme/r.git
  start
  [ "$output" = "result=ERROR reason=credential" ]
  [[ $stderr == *"reason=push-not-https"* ]]
}

# --- where it runs ----------------------------------------------------------------

@test "outside a checkout, or in another repo's, nothing is read or claimed" {
  handed 5
  FROM="$BATS_TEST_TMPDIR" start
  [ "$output" = "result=ERROR reason=not-a-checkout" ]
  git -C "$CHECKOUT" remote set-url origin git@github.com:acme/other.git
  start
  [ "$output" = "result=ERROR reason=wrong-repo" ]
  git -C "$CHECKOUT" remote remove origin
  start
  [ "$output" = "result=ERROR reason=not-a-checkout" ]
  [ ! -s "$CALLS" ]
}

# --- the watch ----------------------------------------------------------------------

# The query asks GitHub for the first event only, so this pins the request.
@test "a PR sent back to draft and made ready again is watched from the first time it was ready" {
  start
  [ "${lines[1]}" = "$(arm "$READY")" ]
  grep -qF 'itemTypes: [READY_FOR_REVIEW_EVENT, CONVERT_TO_DRAFT_EVENT], first: 1)' "$CALLS"
}

@test "a PR opened ready is watched from its creation, later drafts included" {
  pr '[]' "$ISSUE"
  start
  [ "${lines[1]}" = "$(arm 2026-08-01T00:00:00Z)" ]
  pr "$(event ConvertToDraftEvent 2026-08-02T00:00:00Z)" "$ISSUE"
  start
  [ "${lines[1]}" = "$(arm 2026-08-01T00:00:00Z)" ]
}

@test "a PR in draft is refused before anything is claimed" {
  DRAFT=true pr '[]' "$ISSUE"; handed 5
  start
  [ "$output" = "result=ERROR reason=draft" ]
  ! wrote || false
}

@test "a review posted before the last push wakes the printed watch on its first tick" {
  jq -n --arg h "$SHA" '{state: "OPEN", isDraft: false, headRefOid: $h, comments: [],
    statusCheckRollup: [], mergeStateStatus: "CLEAN", reviewDecision: "",
    reviews: [{state: "CHANGES_REQUESTED", author: {login: "human"}, body: "x",
      commit: {oid: ("2" * 40)}, submittedAt: "2026-08-01T06:00:00Z"}]}' > "$STATE_JSON"
  run --separate-stderr bash -c 'cd "$1" && "$2" --pr="$3" --round-dir="$4"' _ \
    "$CHECKOUT" "$START" $PR_URL "$BATS_TEST_TMPDIR/drafts"
  INTERVAL=1 SETTLE=1 run bash -c "${lines[1]}"
  [[ "${lines[-1]}" == result=ACTIVITY* ]] || { echo "$output"; false; }
}

# --- arguments and failures -----------------------------------------------------------

@test "bad arguments read and claim nothing" {
  local args
  for args in "--pr=$PR_URL" "--round-dir=/d" "--pr=$PR_URL --round-dir=" "--pr=acme/r --round-dir=/d" \
              "--pr=$ISSUE --round-dir=/d" "--pr=$PR_URL --pr=$PR_URL --round-dir=/d" \
              "--pr=$PR_URL --issue=5 --round-dir=/d" "--pr=$PR_URL --round-dir=/d --claim"; do
    # shellcheck disable=SC2086  # split into arguments on purpose
    run "$START" $args
    [ "$output" = "result=ERROR reason=bad-args" ] || { echo "$args: $output"; false; }
  done
  [ ! -s "$CALLS" ]
}

@test "a failed PR read is an error, and an unreadable one says so" {
  echo '{"data":{"repository":{"pullRequest":null}}}' > "$PR_JSON"
  start
  [ "$output" = "result=ERROR reason=pr-view-shape" ]
  rm "$PR_JSON"
  start
  [ "$output" = "result=ERROR reason=pr-view" ]
}

@test "another forge is refused" {
  FORGE=gitlab start
  [ "$output" = "result=ERROR reason=unsupported-forge" ]
}
