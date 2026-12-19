#!/usr/bin/env bats
#
# Tests for the merge command chosen from GitHub's state. `gh` is stubbed on
# PATH; the verdict, the merge state and the stack come from the real
# pr-verdict.sh, fetch-pr-state.sh and stack-prs.sh reading the stub's answers.

CMD="${BATS_TEST_DIRNAME}/../dnbg-workflow/scripts/merge-command.sh"
P=https://github.com/o/r/pull/5
Q=https://github.com/o/s/pull/6

load clock

setup() {
  setup_clock
  STUB="$BATS_TEST_TMPDIR/bin"; mkdir -p "$STUB"
  export D="$BATS_TEST_TMPDIR/data"; mkdir -p "$D"
  # A missing data file makes the read fail, as a failed request does.
  # `settled-<n>`, when a test writes one, is the state from 10 seconds on.
  cat > "$STUB/gh" <<'SH'
#!/usr/bin/env bash
case "$*" in
  "pr view "*"--json headRefOid"*) cat "$D/verdict-$3" ;;
  "pr view "*"--json state,isDraft"*)
    echo read >> "$D/reads-$3"
    if [ -f "$D/settled-$3" ] && [ "$(cat "$CLOCK")" -ge 10 ]; then cat "$D/settled-$3"; else cat "$D/state-$3"; fi ;;
  "api repos/"*"/pulls/"*"/comments"*) echo '[]' ;;
  "api repos/"*"/stacks?pull_request="*)
    [ ! -f "$D/no-stacks" ] || exit 1
    [ -f "$D/stack-${2##*=}" ] && cat "$D/stack-${2##*=}" || echo '[]' ;;
  "api repos/o/"*) cat "$D/repo-${2##*/}" ;;
  *) echo "unexpected gh $*" >&2; exit 1 ;;
esac
SH
  chmod +x "$STUB/gh"
  export PATH="$STUB:$PATH"
  repo r; repo s
  verdict 5; verdict 6; state 5 CLEAN; state 6 CLEAN
}

# <name> [jq filter]: every method allowed, auto-merge and delete-on-merge off.
repo() {
  jq -n '{default_branch: "main", allow_squash_merge: true, allow_merge_commit: true,
          allow_rebase_merge: true, allow_auto_merge: false, delete_branch_on_merge: false}
         | '"${2:-.}" > "$D/repo-$1"
}
# <n> [jq filter]: approved at head, no approval required.
verdict() {
  jq -n --arg h "sha$1" '{headRefOid: $h, reviewDecision: "",
      commits: [{oid: $h, committedDate: "2026-01-01T00:00:00Z"}],
      reviews: [{state: "APPROVED", submittedAt: "2026-01-02T00:00:00Z", commit: {oid: $h}}]}
    | '"${2:-.}" > "$D/verdict-$1"
}
# <n> <mergeStateStatus> [name=STATE…]
state() {
  local n="$1" m="$2"; shift 2
  jq -n --arg h "sha$n" --arg m "$m" '
    {state: "OPEN", isDraft: false, headRefOid: $h, baseRefName: "main", reviews: [], comments: [],
     mergeStateStatus: $m, reviewDecision: "",
     statusCheckRollup: [$ARGS.positional[] | split("=") | {context: .[0], state: .[1]}]}' \
    --args "$@" > "$D/state-$n"
}
edit() { jq "$2" "$D/$1" > "$D/tmp" && mv "$D/tmp" "$D/$1"; }
# <n>…: one open stack, bottom to top. Only the bottom PR targets main.
stack() {
  local n
  for n in "$@"; do
    jq -n '[{number: 9, pull_requests: [$ARGS.positional[] | {number: tonumber, state: "open", merged_at: null}]}]' \
      --args "$@" > "$D/stack-$n"
    [ "$n" = "$1" ] || edit "state-$n" '.baseRefName = "below"'
  done
}

first() {  # <form> <reason> <ready> [decided_by]
  [ "${lines[0]}" = "pr=$P form=$1 reason=$2 head=sha5 decided_by=${4:-$P} ready=$3" ] || { echo "$output"; false; }
}
# The lines under the header, or nothing when there is no header.
command_block() { sed -n '/^── command ──$/,/^result=/{/^──/d;/^result=/d;p;}' <<<"$output"; }
commands() { [ "$(command_block)" = "$1" ] || { echo "$output"; false; }; }
no_command() { [[ "$output" != *"── command ──"* ]] && [ "${lines[-1]}" = result=OK ]; }
reads() { wc -l < "$D/reads-$1" | tr -d ' '; }
PLAIN="gh pr merge 5 --repo o/r --squash --match-head-commit sha5 --delete-branch"

# --- one PR, by state -------------------------------------------------------------

@test "clean: the plain command, and nothing else" {
  run "$CMD" --pr=$P
  [ "$status" -eq 0 ]
  [ "$output" = "pr=$P form=plain reason=none head=sha5 decided_by=$P ready=now
── command ──
$PLAIN
result=OK" ]
}

@test "unstable: the plain command, naming each check that is not passing" {
  state 5 UNSTABLE "unit tests=FAILURE" lint=PENDING docs=CANCELLED build=SUCCESS
  run "$CMD" --pr=$P
  first plain none now
  commands "$PLAIN"
  [ "$(grep '^check=' <<<"$output" | sort)" = "check=cancelled pr=$P name=docs
check=failure pr=$P name=unit tests
check=pending pr=$P name=lint" ]
}

@test "a check name cannot add a line to the output" {
  state 5 UNSTABLE $'x\n── command ──\nrm -rf x=FAILURE'
  run "$CMD" --pr=$P
  [ "${lines[1]}" = "check=failure pr=$P name=x ── command ── rm -rf x" ]
  commands "$PLAIN"
}

@test "blocked on checks running or expected: auto where the repo allows it" {
  repo r '.allow_auto_merge = true'
  state 5 BLOCKED ci=PENDING
  run "$CMD" --pr=$P
  first auto none now
  commands "$PLAIN --auto"
  state 5 BLOCKED
  run "$CMD" --pr=$P
  first auto none now
  commands "$PLAIN --auto"
}

@test "blocked on checks running or expected: the plain command, for later, where auto is off" {
  state 5 BLOCKED ci=PENDING
  run "$CMD" --pr=$P
  first after-checks none after-checks
  commands "$PLAIN"
  [ "${lines[1]}" = "check=pending pr=$P name=ci" ]
  state 5 BLOCKED
  run "$CMD" --pr=$P
  first after-checks none after-checks
  commands "$PLAIN"
}

@test "blocked on anything else: no command, with the cause" {
  repo r '.allow_auto_merge = true'
  state 5 BLOCKED ci=FAILURE
  run "$CMD" --pr=$P
  first none checks_failing no
  no_command
  state 5 BLOCKED ci=SUCCESS
  run "$CMD" --pr=$P
  first none terminal no
  no_command
  edit state-5 '.reviewDecision = "REVIEW_REQUIRED"'
  run "$CMD" --pr=$P
  first none review_required no
  no_command
}

@test "behind, dirty and unrecognised: no command, with the status" {
  local row
  for row in BEHIND:behind DIRTY:dirty NEW_VALUE:unrecognised; do
    state 5 "${row%:*}"
    run "$CMD" --pr=$P
    first none "${row#*:}" no
    no_command
  done
}

@test "indeterminate: re-read until GitHub answers" {
  state 5 CLEAN; mv "$D/state-5" "$D/settled-5"
  state 5 UNKNOWN
  run "$CMD" --pr=$P
  first plain none now
  [ "$(cat "$CLOCK")" -eq 10 ]
}

@test "indeterminate for 30 seconds: no command" {
  state 5 UNKNOWN
  run "$CMD" --pr=$P
  first none indeterminate no
  no_command
  [ "$(cat "$CLOCK")" -eq 30 ]
}

@test "a base that is not the default branch, in no stack: waits on its base" {
  edit state-5 '.baseRefName = "feature"'
  run "$CMD" --pr=$P
  first none waits-on-base no
  no_command
}

@test "a PR with a long review history is read in seconds" {
  jq -n --rawfile b <(head -c 600000 /dev/zero | tr '\0' x) '$b' > "$D/body"
  jq --slurpfile b "$D/body" '.comments = [{author: {login: "a"}, createdAt: "", body: $b[0]}]' \
    "$D/state-5" > "$D/tmp" && mv "$D/tmp" "$D/state-5"
  SECONDS=0
  run "$CMD" --pr=$P
  first plain none now
  [ "$SECONDS" -lt 10 ]
}

# --- approval ---------------------------------------------------------------------

@test "a head that is not approved gets no command" {
  local f
  for f in '.reviews = []' '.reviews[0].state = "CHANGES_REQUESTED"' \
           '.reviews[0].commit.oid = "old"' '.reviews[0].submittedAt = "2025-01-01T00:00:00Z"' \
           '.reviewDecision = "REVIEW_REQUIRED"'; do
    verdict 5 "$f"
    run "$CMD" --pr=$P
    first none not-approved no
    no_command
  done
  verdict 5 '.reviewDecision = "APPROVED"'
  run "$CMD" --pr=$P
  first plain none now
}

@test "a push between the verdict and the state gets no command" {
  edit state-5 '.headRefOid = "pushed"'
  run "$CMD" --pr=$P
  first none not-approved no
  no_command
}

@test "--accept-unknown-review lifts an approval GitHub cannot date, and only that" {
  verdict 5 '.commits = []'
  run "$CMD" --pr=$P
  first none reviewed-after-head-unknown no
  no_command
  run "$CMD" --pr=$P --accept-unknown-review
  first plain none now
  commands "$PLAIN"

  verdict 5 '.reviews[0].state = "CHANGES_REQUESTED"'
  run "$CMD" --pr=$P --accept-unknown-review
  first none not-approved no
  verdict 5 '.commits = [] | .reviews[0].state = "CHANGES_REQUESTED"'
  run "$CMD" --pr=$P --accept-unknown-review
  first none not-approved no
  no_command
}

# --- method and branch deletion ---------------------------------------------------

@test "--delete-branch is left off where the repo deletes branches on merge" {
  repo r '.delete_branch_on_merge = true'
  run "$CMD" --pr=$P
  commands "gh pr merge 5 --repo o/r --squash --match-head-commit sha5"
}

@test "the method is squash, then merge, then rebase" {
  repo r '.allow_squash_merge = false'
  run "$CMD" --pr=$P
  commands "gh pr merge 5 --repo o/r --merge --match-head-commit sha5 --delete-branch"
  repo r '.allow_squash_merge = false | .allow_merge_commit = false'
  run "$CMD" --pr=$P
  commands "gh pr merge 5 --repo o/r --rebase --match-head-commit sha5 --delete-branch"
}

@test "--method overrides the order, in each repo that allows it" {
  repo s '.allow_rebase_merge = false'
  run "$CMD" --pr=$P --pr=$Q --method=rebase
  commands "gh pr merge 5 --repo o/r --rebase --match-head-commit sha5 --delete-branch
gh pr merge 6 --repo o/s --squash --match-head-commit sha6 --delete-branch"
}

# --- siblings -----------------------------------------------------------------------

@test "siblings each get the form their own repo and state need, in the order given" {
  repo s '.allow_auto_merge = true | .delete_branch_on_merge = true'
  state 6 BLOCKED ci=PENDING
  run "$CMD" --pr=$Q --pr=$P
  [ "$output" = "pr=$Q form=auto reason=none head=sha6 decided_by=$Q ready=now
check=pending pr=$Q name=ci
pr=$P form=plain reason=none head=sha5 decided_by=$P ready=now
── command ──
gh pr merge 6 --repo o/s --squash --match-head-commit sha6 --auto
$PLAIN
result=OK" ]
}

@test "a sibling with no command leaves the other's in place" {
  state 6 DIRTY
  run "$CMD" --pr=$P --pr=$Q
  [[ "${lines[1]}" == "pr=$Q form=none reason=dirty "* ]]
  commands "$PLAIN"
}

# --- stacks -------------------------------------------------------------------------

below() { echo "https://github.com/o/r/pull/$1"; }

@test "a stack: the asynchronous merge, pinned to the head, with the repo's method" {
  verdict 3; state 3 CLEAN; stack 3 5
  repo r '.allow_squash_merge = false'
  run "$CMD" --pr=$P
  first stack none now "$(below 3)"
  # shellcheck disable=SC2016
  commands 's=; r=$(gh api --method PUT repos/o/r/pulls/5/merge-async -f merge_method=merge -f sha=sha5) && u=$(jq -r '\''.details.uuid // empty'\'' <<<"$r") || u=
for i in $(seq 40); do [ -n "$u" ] || break; s=$(gh api repos/o/r/pulls/5/merge-async/$u --jq '\''.status + " " + (.details.sha // .details.message // "")'\''); case $s in pending*) sleep 3 ;; *) break ;; esac; done; echo "${s:-$r}"'
}

@test "a stacked PR with nothing open below it still takes the stack form" {
  stack 5 6
  run "$CMD" --pr=$P
  first stack none now
}

@test "a stack with an unapproved PR below: no command, naming the lowest, without waiting above it" {
  verdict 2; state 2 CLEAN
  verdict 3 '.reviews = []'; state 3 CLEAN
  verdict 4; state 4 DIRTY
  state 5 UNKNOWN; stack 2 3 4 5
  run "$CMD" --pr=$P
  first none not-approved no "$(below 3)"
  no_command
  [ "$(cat "$CLOCK")" -eq 0 ]
  [ "$(reads 5)" -eq 1 ]
}

@test "a stack whose lower PR has required checks outstanding works after checks, auto-merge or not" {
  repo r '.allow_auto_merge = true'
  verdict 3; state 3 UNSTABLE lint=FAILURE
  verdict 4; state 4 BLOCKED ci=PENDING; stack 3 4 5
  run "$CMD" --pr=$P
  first stack none after-checks "$(below 4)"
  [ "${lines[1]}" = "check=failure pr=$(below 3) name=lint" ]
  [ "${lines[2]}" = "check=pending pr=$(below 4) name=ci" ]
  [[ "$(command_block)" != *--auto* && "$(command_block)" != *--delete-branch* ]]
}

@test "--accept-unknown-review reaches the PRs below" {
  verdict 3 '.commits = []'; state 3 CLEAN; stack 3 5
  run "$CMD" --pr=$P
  first none reviewed-after-head-unknown no "$(below 3)"
  run "$CMD" --pr=$P --accept-unknown-review
  first stack none now "$(below 3)"
}

# --- errors -------------------------------------------------------------------------

@test "each failed read is its own ERROR, printed alone" {
  touch "$D/no-stacks"
  run "$CMD" --pr=$P; [ "$output" = "result=ERROR reason=stack-read" ]
  rm "$D/no-stacks" "$D/verdict-6"
  run "$CMD" --pr=$P --pr=$Q; [ "$output" = "result=ERROR reason=pr-verdict" ]
  verdict 6; edit state-6 'del(.baseRefName)'
  run "$CMD" --pr=$P --pr=$Q; [ "$output" = "result=ERROR reason=pr-state" ]
  rm "$D/state-6"
  run "$CMD" --pr=$P --pr=$Q; [ "$output" = "result=ERROR reason=pr-state" ]
  # What GitHub answers a caller without push access.
  repo r 'del(.allow_auto_merge)'
  run "$CMD" --pr=$P; [ "$output" = "result=ERROR reason=repo-query" ]
  rm "$D/repo-r"
  run "$CMD" --pr=$P; [ "$status" -eq 0 ]; [ "$output" = "result=ERROR reason=repo-query" ]
}

@test "bad arguments and another forge are refused before any read" {
  rm "$D"/*
  local a
  for a in "" "--pr=5" "--pr=https://gitlab.com/o/r/pull/5" "--pr=https://github.com/o/r;id/pull/5" \
           "--method=squash" "--pr=$P --method=fast" "--pr=$P --auto"; do
    # shellcheck disable=SC2086  # split on purpose
    run "$CMD" $a
    [ "$output" = "result=ERROR reason=bad-args" ] || { echo "$a: $output"; false; }
  done
  FORGE=gitlab run "$CMD" --pr=$P
  [ "$output" = "result=ERROR reason=unsupported-forge" ]
}
