#!/usr/bin/env bash
# Print the watch-pr.sh invocation to arm, built from GitHub, for a caller with
# no `── re-arm ──` line to run: a watch killed without a result, one that ended
# on a result that prints none, or a PR taken over from another session. Starts
# nothing.
#
#   watch-arm.sh <owner/repo> <pr> --role=author|reviewer [--slug=<login>] \
#     [--merge-stage] [--round-dir=<dir>]
#
# Prints the line in the form a `── re-arm ──` line has, under that header,
# then exactly one result line, then exits 0:
#   result=OK role=<role> stage=review|merge
#   result=NONE reason=no-review|no-reviewed-head
#                                          # a reviewer with no verdict posted, or one
#                                          # whose head is unrecoverable: no line
#   result=REFUSED reason=not-approved|reviewed-after-head-unknown
#                                          # --merge-stage on a head not approved: no line
#   result=ERROR reason=bad-args|role|pr-view|pr-view-shape|pr-verdict
#
# `--slug` is whose activity the watch ignores. Without it, the role resolver
# answers, as it does for watch-pr.sh's author role.
#
# AUTHOR. The watch starts at the PR's head with `since` at this script's own
# clock, so it covers what happens from here on, and with no verdict handled, so
# a verdict standing at head wakes it at once. What came before is one read,
# printed above the line as `── next ──`: the round since the PR went to review,
# which is the first `ready_for_review` event when the PR was opened as a draft
# and its creation otherwise. The first, so a PR sent back to draft keeps what
# was posted before. That read repeats whatever was already handled; it misses
# nothing posted since review began. `since` is not the head commit's date: a
# review landing on an old head after the watch died, followed by a push made
# for another reason, would then predate `since` with its verdict no longer at
# head, and never be reported.
#
# With `--merge-stage` the line is merge-wait.md's: since the approval, and that
# verdict handled, after pr-verdict.sh confirms HEAD is approved by
# approval.md's rule. Whether the review was clean is the caller's judgement,
# which is why the flag is theirs to pass.
#
# REVIEWER. The watch starts at the head the bot last gave a verdict on, from
# that review's `reviewed-sha` stamp (its `commit_id` when it has none, since a
# force-push re-anchors `commit_id` and not the stamp), with `since` at that
# review's submission. A `COMMENTED` review, which an inline reply creates, is
# no verdict and is skipped; a dismissed one still records what was reviewed.
# The watch may wake on something already handled and misses nothing posted
# after that verdict. `--last-verdict` stays empty: it filters other reviewers'
# verdicts, and one standing at head wakes the watch once.
#
# `--last-checks` is never printed. It records what the caller was told, which
# GitHub does not hold, so a red check already reported comes back once.
#
# Reads the 100 latest reviews, so a bot verdict older than that is not found.
set -euo pipefail
unset GH_TOKEN

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib-role.sh
. "$HERE/lib-role.sh"

REPO=""; PR=""; ROLE=""; SLUG=""; MERGE_STAGE=0; ROUND_DIR=""
bad=0; pos=0
for arg in "$@"; do
  case "$arg" in
    --role=*)      ROLE="${arg#--role=}" ;;
    --slug=*)      SLUG="${arg#--slug=}" ;;
    --merge-stage) MERGE_STAGE=1 ;;
    --round-dir=*) ROUND_DIR="${arg#--round-dir=}" ;;
    --*)           bad=1 ;;
    *) pos=$(( pos + 1 ))
       case $pos in 1) REPO="$arg" ;; 2) PR="$arg" ;; *) bad=1 ;; esac ;;
  esac
done

case "$ROLE" in author|reviewer) ;; *) bad=1 ;; esac
case "$REPO" in */*/*) bad=1 ;; ?*/?*) ;; *) bad=1 ;; esac
case "$PR" in ''|*[!0-9]*) bad=1 ;; esac
[ "$MERGE_STAGE" = 1 ] && [ "$ROLE" != author ] && bad=1
case $ROUND_DIR in /*|'') ;; *) ROUND_DIR="$PWD/$ROUND_DIR" ;; esac

result() { echo "result=$*"; exit 0; }
[ "$bad" = 1 ] && result ERROR reason=bad-args

shq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

if [ -z "$SLUG" ]; then
  SLUG=$(role_login "$ROLE" "$REPO")
  [ -n "$SLUG" ] || result ERROR reason=role
fi

# shellcheck disable=SC2016  # GraphQL variables, not shell ones
QUERY='query($owner: String!, $name: String!, $number: Int!) {
  repository(owner: $owner, name: $name) {
    pullRequest(number: $number) {
      headRefOid isDraft createdAt
      timelineItems(itemTypes: [READY_FOR_REVIEW_EVENT, CONVERT_TO_DRAFT_EVENT], first: 1) {
        nodes { __typename ... on ReadyForReviewEvent { createdAt } }
      }
      reviews(last: 100) {
        nodes { state submittedAt body author { login } commit { oid } }
      }
    }
  }
}'
J=$(gh api graphql -F owner="${REPO%%/*}" -F name="${REPO#*/}" -F number="$PR" \
      -f query="$QUERY" 2>/dev/null) || result ERROR reason=pr-view

# One record, unit-separated, so an empty field keeps its place. The ready time:
# a first event that is a conversion to draft means the PR was opened ready.
FIELDS=$(printf '%s' "$J" | jq -r --arg slug "${SLUG%\[bot\]}" '
  .data.repository.pullRequest as $p
  | ($p.reviews.nodes // [])
  | map(select(((.author.login // "") | rtrimstr("[bot]")) == $slug)
        | select(.state == "APPROVED" or .state == "CHANGES_REQUESTED" or .state == "DISMISSED"))
  | last as $v
  | [ $p.headRefOid // "",
      ($p.isDraft | tostring),
      (($p.timelineItems.nodes // [])[0] as $e
       | if $e.__typename == "ReadyForReviewEvent" then $e.createdAt else $p.createdAt end // ""),
      (if $v == null then ""
       else ((($v.body // "") | [scan("<!-- reviewed-sha: ([0-9a-f]{40}) -->")] | last | .[0]?)
             // $v.commit.oid // "") end),
      ($v.submittedAt // "")
    ] | join("\u001f")' 2>/dev/null) || result ERROR reason=pr-view-shape

IFS=$'\x1f' read -r HEAD DRAFT READY REVIEWED REVIEWED_AT <<EOF
$FIELDS
EOF
case $HEAD in *[!0123456789abcdef]*|'') result ERROR reason=pr-view-shape ;; esac
[ -n "$READY" ] || result ERROR reason=pr-view-shape

round_flag=""
[ -n "$ROUND_DIR" ] && round_flag=" --round-dir=$(shq "$ROUND_DIR")"

arm() {  # <window> <head> <since> <flags> <last-verdict>
  printf '── re-arm ──\n'
  printf 'WINDOW=%s "%s/watch-pr.sh" %s %s %s %s %s --role=%s%s%s --last-verdict=%s\n' \
    "$1" "$HERE" "$REPO" "$PR" "$2" "$3" "$SLUG" "$ROLE" "$4" "$round_flag" "$5"
}

if [ "$ROLE" = reviewer ]; then
  [ -n "$REVIEWED_AT" ] || result NONE reason=no-review
  # No stamp, and a force-push left its commit unreachable: what was reviewed
  # is unknown, so there is nothing to diff from.
  case $REVIEWED in *[!0123456789abcdef]*|'') result NONE reason=no-reviewed-head ;; esac
  draft_flag=""
  [ "$DRAFT" = true ] && draft_flag=" --was-draft"
  arm 21600 "$REVIEWED" "$REVIEWED_AT" "$draft_flag" ""
  result OK role=reviewer stage=review
fi

next_read() {
  printf '── next ──\n'
  printf '"%s/pr-round.sh" %s %s "" %s %s\n' "$HERE" "$REPO" "$PR" "$READY" "$SLUG"
}

if [ "$MERGE_STAGE" = 0 ]; then
  next_read
  arm 1800 "$HEAD" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "" ""
  result OK role=author stage=review
fi

V=$("$HERE/pr-verdict.sh" "$REPO" "$PR")
case $V in result=OK*) ;; *) result ERROR reason=pr-verdict ;; esac
field() { printf '%s\n' " ${V#result=OK} " | sed -n "s/.* $1=\([^ ]*\) .*/\1/p"; }
if [ "$(field reviewed_after_head)" = unknown ]; then
  result REFUSED reason=reviewed-after-head-unknown
fi
case "$(field verdict) $(field at_head) $(field reviewed_after_head) $(field review_decision)" in
  "APPROVED 1 1 "|"APPROVED 1 1 APPROVED") ;;
  *) result REFUSED reason=not-approved ;;
esac
next_read
arm 21600 "$(field head)" "$(field verdict_at)" " --merge-stage" "$(field verdict_sha)"
result OK role=author stage=merge
