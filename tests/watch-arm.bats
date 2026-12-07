#!/usr/bin/env bats
#
# Tests for the arm line built from GitHub. `gh` is stubbed on PATH and
# dispatches on the arguments, serving watch-arm.sh's own query, pr-verdict.sh's
# read, and the reads watch-pr.sh and pr-round.sh make, so a printed line can be
# run as printed against the same PR.

ARM="${BATS_TEST_DIRNAME}/../dnbg-workflow/scripts/watch-arm.sh"

load trace-dir
load clock
# Each printed line is run, which starts a watch; see tests/reap.bash.
load reap

sha40() { printf '%040d' "$1"; }

setup() {
  contain_traces
  # The author's login comes from the role resolver, so no role setup of the
  # developer's may reach it: unconfigured, it falls back to `operator` below.
  local v; for v in $(compgen -v DNBG_); do unset "$v"; done
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"
  STUB="$BATS_TEST_TMPDIR/bin"; mkdir -p "$STUB"
  export ARM_JSON="$BATS_TEST_TMPDIR/arm.json"
  export VERDICT_JSON="$BATS_TEST_TMPDIR/verdict.json"
  export STATE_JSON="$BATS_TEST_TMPDIR/state.json"
  export FAIL_ARM="$BATS_TEST_TMPDIR/fail_arm"
  export CALLS="$BATS_TEST_TMPDIR/calls"; : > "$CALLS"
  setup_clock
  # watch-arm.sh's query is the one naming timelineItems; pr-threads.sh's names
  # reviewThreads.
  cat > "$STUB/gh" <<'EOF'
#!/usr/bin/env bash
echo "$*" >> "$CALLS"
case "$*" in
  *timelineItems*)               [ -f "$FAIL_ARM" ] && exit 1; cat "$ARM_JSON" ;;
  *reviewThreads*)               echo '{"data":{"repository":{"pullRequest":{"reviewThreads":{"nodes":[]}}}}}' ;;
  "api user"*)                   echo operator ;;
  *"--json headRefOid,reviews"*) cat "$VERDICT_JSON" ;;
  *"--json state,isDraft"*)      cat "$STATE_JSON" ;;
  "pr diff"*)                    printf -- '--- a/a.sh\n+++ b/a.sh\n@@ -1 +1 @@\n-old\n+new\n' ;;
  *pulls/*comments*)             echo '[]' ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$STUB/gh"
  export PATH="$STUB:$PATH"
  # A quiet PR at head 1 for the watch's reads, until a test says otherwise.
  state "$(sha40 1)" '[]'
  verdict "$(sha40 1)" '[]'
}

# watch-arm.sh's GraphQL answer.
arm_pr() {  # <head> <isDraft> <createdAt> <timeline-nodes> <review-nodes>
  jq -n --arg h "$1" --argjson d "$2" --arg c "$3" --argjson t "$4" --argjson r "$5" \
    '{data: {repository: {pullRequest: {headRefOid: $h, isDraft: $d, createdAt: $c,
       timelineItems: {nodes: $t}, reviews: {nodes: $r}}}}}' > "$ARM_JSON"
}

# What `gh pr view --json state,isDraft,…` returns, for fetch-pr-state.sh.
state() {  # <head> <reviews>
  jq -n --arg h "$1" --argjson r "$2" \
    '{state: "OPEN", isDraft: false, headRefOid: $h, reviews: $r, comments: [],
      statusCheckRollup: [], mergeStateStatus: "CLEAN", reviewDecision: ""}' > "$STATE_JSON"
}

# What pr-verdict.sh reads. Head is committed before every review.
verdict() {  # <head> <reviews> [reviewDecision]
  jq -n --arg h "$1" --argjson r "$2" --arg d "${3-}" \
    '{headRefOid: $h, reviewDecision: $d, reviews: $r,
      commits: [{oid: $h, committedDate: "2026-08-03T00:00:00Z"}]}' > "$VERDICT_JSON"
}

ready_at() { printf '[{"__typename":"ReadyForReviewEvent","createdAt":"%s"}]' "$1"; }
converted() { printf '[{"__typename":"ConvertToDraftEvent"}]'; }

# A review node as GraphQL returns one.
review() {  # <state> <login> <commit> <submittedAt> [body]
  jq -cn --arg s "$1" --arg l "$2" --arg c "$3" --arg t "$4" --arg b "${5-}" \
    '{state: $s, author: {login: $l}, commit: {oid: $c}, submittedAt: $t, body: $b}'
}

stamp() { printf 'Looks good.\n<!-- reviewed-sha: %s -->\n<!-- dnbg-workflow 2026.12.6 -->' "$1"; }

next_line() { grep -A1 '^── next ──$' <<<"$output" | tail -1; }
arm_line() { grep -A1 '^── re-arm ──$' <<<"$output" | tail -1; }

# --- author ---------------------------------------------------------------------

@test "an author at the review stage reads from the ready_for_review time and arms at head, now" {
  arm_pr "$(sha40 1)" false 2026-08-01T00:00:00Z "$(ready_at 2026-08-01T05:00:00Z)" '[]'
  run "$ARM" o/r 7 --role=author --round-dir="$BATS_TEST_TMPDIR/drafts"
  [ "$status" -eq 0 ]
  [ "${lines[-1]}" = "result=OK role=author stage=review" ]
  [ "${lines[0]}" = "── next ──" ]
  [[ "$(next_line)" == *'/pr-round.sh" o/r 7 "" 2026-08-01T05:00:00Z operator' ]]
  local line; line=$(arm_line)
  [[ "$line" == "WINDOW=1800 \""*'/watch-pr.sh" o/r 7 '"$(sha40 1)"' 20'*' operator --role=author'* ]]
  [[ "$line" == *" --round-dir='$BATS_TEST_TMPDIR/drafts' --last-verdict=" ]]
  [[ "$line" != *"--last-checks"* ]]
  [[ "$line" != *"--merge-stage"* ]]
}

@test "an author on a PR that was never a draft reads from its creation" {
  arm_pr "$(sha40 1)" false 2026-08-01T00:00:00Z '[]' '[]'
  run "$ARM" o/r 7 --role=author
  [ "${lines[-1]}" = "result=OK role=author stage=review" ]
  [[ "$(next_line)" == *' "" 2026-08-01T00:00:00Z operator' ]]
}

# The query asks for the first of either event; only a ready_for_review first
# means the PR was opened as a draft.
@test "an author on a PR opened ready and later sent to draft reads from its creation" {
  arm_pr "$(sha40 1)" false 2026-08-01T00:00:00Z "$(converted)" '[]'
  run "$ARM" o/r 7 --role=author
  [[ "$(next_line)" == *' "" 2026-08-01T00:00:00Z operator' ]]
}

# The query asks GitHub for the first event only, so the first ready_for_review
# is the one served; the case pins that the request is for the first.
@test "a PR made ready, sent back to draft and made ready again reads from the first" {
  arm_pr "$(sha40 1)" false 2026-08-01T00:00:00Z "$(ready_at 2026-08-01T05:00:00Z)" '[]'
  run "$ARM" o/r 7 --role=author
  [[ "$(next_line)" == *' "" 2026-08-01T05:00:00Z operator' ]]
  grep -qF 'itemTypes: [READY_FOR_REVIEW_EVENT, CONVERT_TO_DRAFT_EVENT], first: 1)' "$CALLS"
}

@test "a review posted on an old head before a later push is returned by the printed read" {
  arm_pr "$(sha40 2)" false 2026-08-01T00:00:00Z "$(ready_at 2026-08-01T05:00:00Z)" '[]'
  # Reviewed at head 1, then the author pushed head 2.
  state "$(sha40 2)" "[$(review CHANGES_REQUESTED human "$(sha40 1)" 2026-08-02T00:00:00Z 'four things below')]"
  verdict "$(sha40 2)" "[$(review CHANGES_REQUESTED human "$(sha40 1)" 2026-08-02T00:00:00Z)]"
  run "$ARM" o/r 7 --role=author
  [ "${lines[-1]}" = "result=OK role=author stage=review" ]
  local read; read=$(next_line)
  run bash -c "$read"
  [ "$status" -eq 0 ]
  [[ "$output" == *"four things below"* ]]
  [[ "${lines[-1]}" == result=OK* ]]
}

@test "an author with --merge-stage on an approved head prints merge-wait's line" {
  arm_pr "$(sha40 1)" false 2026-08-01T00:00:00Z '[]' '[]'
  verdict "$(sha40 1)" "[$(review APPROVED bot "$(sha40 1)" 2026-08-04T00:00:00Z)]"
  run "$ARM" o/r 7 --role=author --merge-stage --round-dir="$BATS_TEST_TMPDIR/d"
  [ "${lines[-1]}" = "result=OK role=author stage=merge" ]
  [[ "$(next_line)" == *' "" 2026-08-01T00:00:00Z operator' ]]
  local line; line=$(arm_line)
  [[ "$line" == "WINDOW=21600 \""*"/watch-pr.sh\" o/r 7 $(sha40 1) 2026-08-04T00:00:00Z operator --role=author --merge-stage --round-dir='$BATS_TEST_TMPDIR/d' --last-verdict=$(sha40 1)" ]]
}

@test "--merge-stage accepts a required approval that reads APPROVED" {
  arm_pr "$(sha40 1)" false 2026-08-01T00:00:00Z '[]' '[]'
  verdict "$(sha40 1)" "[$(review APPROVED bot "$(sha40 1)" 2026-08-04T00:00:00Z)]" APPROVED
  run "$ARM" o/r 7 --role=author --merge-stage
  [ "${lines[-1]}" = "result=OK role=author stage=merge" ]
}

@test "--merge-stage is refused on a head that is not approved" {
  arm_pr "$(sha40 2)" false 2026-08-01T00:00:00Z '[]' '[]'
  verdict "$(sha40 2)" "[$(review APPROVED bot "$(sha40 1)" 2026-08-04T00:00:00Z)]"
  run "$ARM" o/r 7 --role=author --merge-stage
  [ "$output" = "result=REFUSED reason=not-approved" ]
}

@test "--merge-stage is refused while a required review is still outstanding" {
  arm_pr "$(sha40 1)" false 2026-08-01T00:00:00Z '[]' '[]'
  verdict "$(sha40 1)" "[$(review APPROVED bot "$(sha40 1)" 2026-08-04T00:00:00Z)]" REVIEW_REQUIRED
  run "$ARM" o/r 7 --role=author --merge-stage
  [ "$output" = "result=REFUSED reason=not-approved" ]
}

@test "--merge-stage names an unknown reviewed_after_head rather than arming" {
  arm_pr "$(sha40 1)" false 2026-08-01T00:00:00Z '[]' '[]'
  jq -n --arg h "$(sha40 1)" --argjson r "[$(review APPROVED bot "$(sha40 1)" 2026-08-04T00:00:00Z)]" \
    '{headRefOid: $h, reviewDecision: "", reviews: $r, commits: []}' > "$VERDICT_JSON"
  run "$ARM" o/r 7 --role=author --merge-stage
  [ "$output" = "result=REFUSED reason=reviewed-after-head-unknown" ]
}

@test "--merge-stage calls changes requested not-approved, dated or not" {
  arm_pr "$(sha40 1)" false 2026-08-01T00:00:00Z '[]' '[]'
  jq -n --arg h "$(sha40 1)" --argjson r "[$(review CHANGES_REQUESTED bot "$(sha40 1)" 2026-08-04T00:00:00Z)]" \
    '{headRefOid: $h, reviewDecision: "", reviews: $r, commits: []}' > "$VERDICT_JSON"
  run "$ARM" o/r 7 --role=author --merge-stage
  [ "$output" = "result=REFUSED reason=not-approved" ]
}

# --- reviewer -------------------------------------------------------------------

@test "a reviewer arms from its latest verdict's stamp and submission" {
  arm_pr "$(sha40 3)" false 2026-08-01T00:00:00Z '[]' \
    "[$(review CHANGES_REQUESTED bot "$(sha40 1)" 2026-08-02T00:00:00Z "$(stamp "$(sha40 1)")"),
      $(review APPROVED bot "$(sha40 2)" 2026-08-05T00:00:00Z "$(stamp "$(sha40 2)")")]"
  run "$ARM" o/r 7 --role=reviewer --slug=bot
  [ "${lines[-1]}" = "result=OK role=reviewer stage=review" ]
  [ "${lines[0]}" = "── re-arm ──" ]
  [[ "$output" != *"── next ──"* ]]
  [[ "$(arm_line)" == "WINDOW=21600 \""*"/watch-pr.sh\" o/r 7 $(sha40 2) 2026-08-05T00:00:00Z bot --role=reviewer --last-verdict=" ]]
}

@test "a reviewer whose latest review carries no stamp arms from its commit" {
  arm_pr "$(sha40 3)" false 2026-08-01T00:00:00Z '[]' \
    "[$(review APPROVED bot "$(sha40 2)" 2026-08-05T00:00:00Z 'no stamp here')]"
  run "$ARM" o/r 7 --role=reviewer --slug=bot
  [[ "$(arm_line)" == *"o/r 7 $(sha40 2) 2026-08-05T00:00:00Z bot "* ]]
}

# A force-push moves a review's commit onto the rewritten commit; the stamp
# keeps the SHA that was read.
@test "a reviewer whose review was re-anchored by a force-push arms from the stamp" {
  arm_pr "$(sha40 9)" false 2026-08-01T00:00:00Z '[]' \
    "[$(review APPROVED bot "$(sha40 9)" 2026-08-05T00:00:00Z "$(stamp "$(sha40 2)")")]"
  run "$ARM" o/r 7 --role=reviewer --slug=bot
  [[ "$(arm_line)" == *"o/r 7 $(sha40 2) 2026-08-05T00:00:00Z bot "* ]]
}

@test "a reviewer's COMMENTED review is skipped for the verdict before it" {
  arm_pr "$(sha40 3)" false 2026-08-01T00:00:00Z '[]' \
    "[$(review CHANGES_REQUESTED bot "$(sha40 1)" 2026-08-02T00:00:00Z "$(stamp "$(sha40 1)")"),
      $(review COMMENTED bot "$(sha40 3)" 2026-08-06T00:00:00Z 'a reply')]"
  run "$ARM" o/r 7 --role=reviewer --slug=bot
  [[ "$(arm_line)" == *"o/r 7 $(sha40 1) 2026-08-02T00:00:00Z bot "* ]]
}

@test "a reviewer's dismissed verdict is still what it last reviewed" {
  arm_pr "$(sha40 3)" false 2026-08-01T00:00:00Z '[]' \
    "[$(review DISMISSED bot "$(sha40 2)" 2026-08-05T00:00:00Z "$(stamp "$(sha40 2)")")]"
  run "$ARM" o/r 7 --role=reviewer --slug=bot
  [[ "$(arm_line)" == *"o/r 7 $(sha40 2) 2026-08-05T00:00:00Z bot "* ]]
}

# Another reviewer's verdict is not the bot's, in either spelling of its login.
@test "a reviewer reads only its own verdicts, under either login spelling" {
  arm_pr "$(sha40 3)" false 2026-08-01T00:00:00Z '[]' \
    "[$(review APPROVED bot "$(sha40 2)" 2026-08-05T00:00:00Z "$(stamp "$(sha40 2)")"),
      $(review CHANGES_REQUESTED human "$(sha40 3)" 2026-08-06T00:00:00Z)]"
  run "$ARM" o/r 7 --role=reviewer --slug='bot[bot]'
  [[ "$(arm_line)" == *"o/r 7 $(sha40 2) 2026-08-05T00:00:00Z bot[bot] "* ]]
}

@test "a reviewer verdict with no stamp and no reachable commit prints no line" {
  arm_pr "$(sha40 3)" false 2026-08-01T00:00:00Z '[]' \
    '[{"state":"APPROVED","author":{"login":"bot"},"commit":null,"submittedAt":"2026-08-05T00:00:00Z","body":"no stamp"}]'
  run "$ARM" o/r 7 --role=reviewer --slug=bot
  [ "$output" = "result=NONE reason=no-reviewed-head" ]
}

@test "a PR with no review by the bot prints no line" {
  arm_pr "$(sha40 3)" false 2026-08-01T00:00:00Z '[]' \
    "[$(review COMMENTED bot "$(sha40 3)" 2026-08-06T00:00:00Z),
      $(review APPROVED human "$(sha40 3)" 2026-08-06T00:00:00Z)]"
  run "$ARM" o/r 7 --role=reviewer --slug=bot
  [ "$output" = "result=NONE reason=no-review" ]
}

@test "a reviewer on a draft arms with --was-draft" {
  arm_pr "$(sha40 3)" true 2026-08-01T00:00:00Z '[]' \
    "[$(review CHANGES_REQUESTED bot "$(sha40 1)" 2026-08-02T00:00:00Z)]"
  run "$ARM" o/r 7 --role=reviewer --slug=bot
  [[ "$(arm_line)" == *" --role=reviewer --was-draft --last-verdict=" ]]
}

# --- arguments and failures -------------------------------------------------------

@test "arguments that cannot do their job are refused" {
  local args
  for args in "o/r 7" "o/r 7 --role=bystander" "or 7 --role=author" "o/r x --role=author" \
              "o/r 7 --role=reviewer --merge-stage" "o/r 7 --role=author --bogus" "o/r 7 8 --role=author" "o/r/x 7 --role=author"; do
    # shellcheck disable=SC2086  # each case is a word list
    run "$ARM" $args
    [ "$output" = "result=ERROR reason=bad-args" ] || { echo "accepted: $args"; false; }
  done
}

@test "a failed read is an ERROR, and an unreadable one says so" {
  touch "$FAIL_ARM"
  run "$ARM" o/r 7 --role=author
  [ "$output" = "result=ERROR reason=pr-view" ]
  rm "$FAIL_ARM"
  echo '{"data":{"repository":{"pullRequest":null}}}' > "$ARM_JSON"
  run "$ARM" o/r 7 --role=author
  [ "$output" = "result=ERROR reason=pr-view-shape" ]
}

# --- the printed line runs as printed ---------------------------------------------

# Each printed line is run unchanged against the same stubs, with only the poll's
# pace shortened, and must start a watch rather than be refused.
run_line() {
  INTERVAL=1 SETTLE=1 run bash -c "$1"
  [ "$status" -eq 0 ]
  [[ "${lines[-1]}" == result=* ]]
  [[ "${lines[-1]}" != result=ERROR* ]] || { echo "$output"; false; }
}

@test "the author's review-stage line is accepted by watch-pr.sh" {
  arm_pr "$(sha40 1)" false 2026-08-01T00:00:00Z "$(ready_at 2026-08-01T05:00:00Z)" '[]'
  state "$(sha40 1)" "[$(review COMMENTED human "$(sha40 1)" 2999-01-01T00:00:00Z)]"
  run "$ARM" o/r 7 --role=author --round-dir="$BATS_TEST_TMPDIR/drafts"
  run_line "$(arm_line)"
  [[ "${lines[-1]}" == result=ACTIVITY* ]]
}

@test "the author's merge-stage line is accepted by watch-pr.sh" {
  arm_pr "$(sha40 1)" false 2026-08-01T00:00:00Z '[]' '[]'
  verdict "$(sha40 1)" "[$(review APPROVED bot "$(sha40 1)" 2026-08-04T00:00:00Z)]"
  state "$(sha40 1)" "[$(review COMMENTED human "$(sha40 1)" 2999-01-01T00:00:00Z)]"
  run "$ARM" o/r 7 --role=author --merge-stage
  run_line "$(arm_line)"
  [[ "${lines[-1]}" == result=ACTIVITY* ]]
}

@test "the reviewer's line is accepted by watch-pr.sh" {
  arm_pr "$(sha40 3)" false 2026-08-01T00:00:00Z '[]' \
    "[$(review CHANGES_REQUESTED bot "$(sha40 1)" 2026-08-02T00:00:00Z "$(stamp "$(sha40 1)")")]"
  state "$(sha40 3)" '[]'
  run "$ARM" o/r 7 --role=reviewer --slug=bot
  run_line "$(arm_line)"
  [[ "${lines[-1]}" == result=COMMITS* ]]
}
