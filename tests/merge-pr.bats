#!/usr/bin/env bats
#
# Tests for the merge the inbox's Merge button runs. `gh` is stubbed on PATH as
# merge-command.bats stubs it, and records each merge it is asked for in
# $D/merges, one argv a line.

CMD="${BATS_TEST_DIRNAME}/../dnbg-workflow/scripts/merge-pr.sh"
P=https://github.com/o/r/pull/5

load clock
bats_require_minimum_version 1.5.0

setup() {
  setup_clock
  STUB="$BATS_TEST_TMPDIR/bin"; mkdir -p "$STUB"
  export D="$BATS_TEST_TMPDIR/data"; mkdir -p "$D"
  # A missing data file makes the read fail, as a failed request does.
  # `merge-fails`, when a test writes one, makes GitHub refuse the merge.
  cat > "$STUB/gh" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$D/calls"
case "$*" in
  "pr view "*"--json headRefOid"*) cat "$D/verdict-$3" ;;
  "pr view "*"--json state,isDraft"*) cat "$D/state-$3" ;;
  "api repos/"*"/pulls/"*"/comments"*) echo '[]' ;;
  "api repos/"*"/stacks?pull_request="*)
    [ -f "$D/stack-${2##*=}" ] && cat "$D/stack-${2##*=}" || echo '[]' ;;
  "api repos/o/"*) cat "$D/repo-${2##*/}" ;;
  "pr merge "*|"api --method PUT "*)
    echo "$*" >> "$D/merges"
    [ ! -f "$D/merge-fails" ] || { echo "merge refused" >&2; exit 1; }
    echo '{"details":{"uuid":"u1"}}' ;;
  *) echo "unexpected gh $*" >&2; exit 1 ;;
esac
SH
  chmod +x "$STUB/gh"
  export PATH="$STUB:$PATH"
  repo r; verdict 5; state 5 CLEAN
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
# <n>…: one open stack, bottom to top. Only the bottom PR targets main.
stack() {
  local n
  for n in "$@"; do
    jq -n '[{number: 9, pull_requests: [$ARGS.positional[] | {number: tonumber, state: "open", merged_at: null}]}]' \
      --args "$@" > "$D/stack-$n"
    if [ "$n" != "$1" ]; then
      jq '.baseRefName = "below"' "$D/state-$n" > "$D/tmp" && mv "$D/tmp" "$D/state-$n"
    fi
  done
}

merges() { [ "$(cat "$D/merges" 2>/dev/null)" = "$1" ] || { echo "merges: $(cat "$D/merges" 2>/dev/null)"; false; }; }

@test "plain: one gh pr merge, then MERGED" {
  run "$CMD" --pr=$P
  [ "$status" -eq 0 ]
  [ "$output" = "pr=$P form=plain reason=none head=sha5 decided_by=$P ready=now
result=MERGED" ]
  merges "pr merge 5 --repo o/r --squash --delete-branch --match-head-commit sha5"
}

@test "plain in a repo deleting branches on merge, with its only method: no --delete-branch" {
  repo r '.delete_branch_on_merge = true | .allow_squash_merge = false | .allow_merge_commit = false'
  run "$CMD" --pr=$P
  [ "${lines[1]}" = result=MERGED ]
  merges "pr merge 5 --repo o/r --rebase --match-head-commit sha5"
}

@test "auto: the merge with --auto, then AUTO-MERGE" {
  repo r '.allow_auto_merge = true'
  state 5 BLOCKED ci=PENDING
  run "$CMD" --pr=$P
  [ "$output" = "pr=$P form=auto reason=none head=sha5 decided_by=$P ready=now
result=AUTO-MERGE" ]
  merges "pr merge 5 --repo o/r --squash --delete-branch --auto --match-head-commit sha5"
}

@test "stack: one merge-async PUT pinned to the head, no polling, then QUEUED" {
  verdict 3; state 3 CLEAN; stack 3 5
  run "$CMD" --pr=$P
  [ "$output" = "pr=$P form=stack reason=none head=sha5 decided_by=https://github.com/o/r/pull/3 ready=now
result=QUEUED" ]
  merges "api --method PUT repos/o/r/pulls/5/merge-async -f merge_method=squash -f sha=sha5"
  run ! grep -q 'merge-async/' "$D/calls"
}

@test "anything not ready now merges nothing: NOT-READY after the pr= line" {
  state 5 BLOCKED ci=PENDING
  run "$CMD" --pr=$P
  [ "$output" = "pr=$P form=after-checks reason=none head=sha5 decided_by=$P ready=after-checks
result=NOT-READY" ]
  state 5 DIRTY
  run "$CMD" --pr=$P
  [ "$output" = "pr=$P form=none reason=dirty head=sha5 decided_by=$P ready=no
result=NOT-READY" ]
  verdict 5 '.reviews = []'; state 5 CLEAN
  run "$CMD" --pr=$P
  [ "$output" = "pr=$P form=none reason=not-approved head=sha5 decided_by=$P ready=no
result=NOT-READY" ]
  verdict 5; verdict 3; state 3 BLOCKED ci=PENDING; stack 3 5
  run "$CMD" --pr=$P
  [ "${lines[0]}" = "pr=$P form=stack reason=none head=sha5 decided_by=https://github.com/o/r/pull/3 ready=after-checks" ]
  [ "${lines[1]}" = result=NOT-READY ]
  [ ! -f "$D/merges" ]
}

@test "a merge GitHub refuses, as on a moved head, is an ERROR after the pr= line" {
  touch "$D/merge-fails"
  run "$CMD" --pr=$P
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "pr=$P form=plain reason=none head=sha5 decided_by=$P ready=now" ]
  [ "${lines[-1]}" = "result=ERROR reason=merge-failed" ]
}

@test "a failed read is an ERROR alone, merging nothing" {
  rm "$D/verdict-5"
  run "$CMD" --pr=$P
  [ "$output" = "result=ERROR reason=pr-verdict" ]
  [ ! -f "$D/merges" ]
}

@test "bad arguments and another forge are refused before any gh call" {
  local a
  for a in "" "--pr=5" "--pr=https://gitlab.com/o/r/pull/5" "--pr=https://github.com/o/r;id/pull/5" \
           "--pr=$P --pr=$P" "--pr=$P --method=squash" "--method=squash" "$P"; do
    # shellcheck disable=SC2086  # split on purpose
    run "$CMD" $a
    [ "$output" = "result=ERROR reason=bad-args" ] || { echo "$a: $output"; false; }
  done
  FORGE=gitlab run "$CMD" --pr=$P
  [ "$output" = "result=ERROR reason=unsupported-forge" ]
  [ ! -f "$D/calls" ]
}
