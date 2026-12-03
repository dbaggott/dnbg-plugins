#!/usr/bin/env bash
# Where an issue's thread stands, one line per item, so a role orients without
# reading every comment.
#
#   issue-digest.sh <owner/repo> <n>
#
# Prints the lines below, in this order and each group oldest first, then
# exactly one result line, then exits 0. <at> is the comment's creation time,
# <url> its URL, <login> its author.
#   claim state=<UNCLAIMED|OWN|FOREIGN> claim=<id|none> at=<iso|none> [handed_over=0|1] [assignees=… labels=…] url=<url|none>
#   row <at> <url> <first line> · <**Answer:** line>
#   question <at> <url> <first line>
#   verdict <at> <url> <login> <first line>
#   operator <at> <url>
#   other <at> <url> <login> <first line>
#   skipped minimized=<n> usage=<n> superseded=<n> claims=<n>
#   result=OK now=<iso> comments=<count> operator=<login>
#   result=ERROR reason=bad-args|unsupported-forge|not-found|issue-query|issue-query-shape|comments-overflow|operator|claim-<claim-issue.sh reason> now=<iso>
#
# Each comment lands in exactly one line or one `skipped` count, tested in
# this order on its first line:
#   - The `claim` line is `claim-issue.sh`'s answer, with `result=` as `state=`,
#     and `url` the comment holding the claim line it reports. Every comment
#     opening `Claimed by`, `Released by` or `Handed over by` other than that
#     one is `claims`.
#   - A minimized comment is `minimized`: whoever hid it withdrew it.
#   - A review verdict (`lib-review.jq`): the latest per author and kind (spec,
#     set, project) is a `verdict` line, the earlier ones `superseded`. Logins
#     drop a `[bot]` suffix, which GraphQL omits and REST spells.
#   - `Decision log:` opens a `row`. Its first line and its first line opening
#     `**Answer:**`, when it has one, are each cut at 160 characters, as are the
#     first lines of `question` and `verdict` lines.
#   - `Delegated question:` opens a `question` when no row's `**Question:**`
#     line links its URL, else nothing: the row that links it answers it.
#   - `Usage:` alone is `usage`.
#   - The rest are `operator` when the operator wrote it after the latest row
#     comment, or with no row comment at all, and `other`, with the first line
#     cut at 80, when not. A tracking issue keeps its rows in its body's table,
#     which this does not read.
# The operator is `as-role.sh --operator`'s login, the one `claim-issue.sh
# --as` reports. A role falling back to the operator's account posts as that
# login, so its unclassified comments read as `operator` lines.
#
# No comment body appears beyond the lines named above; a role that needs one
# reads it by URL. `comments-overflow` means the thread ran past the page cap.
#
# ⚠️ THE FORGE IS ASSUMED TO BE GITHUB: the `FORGE` guard
# below refuses any other forge. The output above is not GitHub-shaped.
set -euo pipefail
unset GH_TOKEN

now_iso() { date -u +%Y-%m-%dT%H:%M:%SZ; }
fail() { echo "result=ERROR reason=$1 now=$(now_iso)"; exit 0; }

[ "$#" -eq 2 ] || fail bad-args
REPO="$1"; N="$2"
case "$REPO" in */*/*|/*|*/) fail bad-args ;; */*) ;; *) fail bad-args ;; esac
case "$N" in ''|*[!0-9]*) fail bad-args ;; esac

FORGE="${FORGE:-github}"
[ "$FORGE" = github ] || fail unsupported-forge

OWNER="${REPO%%/*}"; NAME="${REPO##*/}"
HERE="$(cd "$(dirname "$0")" && pwd)"
NOW=$(now_iso)

# shellcheck disable=SC2016  # GraphQL variables, bound by the flags below.
Q='query($owner:String!, $repo:String!, $n:Int!, $cursor:String) {
  repository(owner: $owner, name: $repo) {
    issue(number: $n) {
      comments(first: 100, after: $cursor) {
        pageInfo { hasNextPage endCursor }
        nodes { author { login } body createdAt url isMinimized }
      }
    }
  }
}'

# A page cap, so a cursor that never reports its last page cannot loop forever.
MAX_PAGES=${MAX_PAGES:-50}
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
: > "$TMP/nodes"
CURSOR=""
for (( page = 0; ; page++ )); do
  [ "$page" -lt "$MAX_PAGES" ] || fail comments-overflow
  # `-F` for the number, which must reach GraphQL as an Int; `-f` for the rest,
  # so an all-digit owner or repo stays a String.
  PAGE_ARGS=(); [ -z "$CURSOR" ] || PAGE_ARGS=(-f cursor="$CURSOR")
  RAW=$(gh api graphql -f query="$Q" -f owner="$OWNER" -f repo="$NAME" -F n="$N" \
          ${PAGE_ARGS[@]+"${PAGE_ARGS[@]}"} 2>/dev/null) || true
  # Stdout is parsed regardless of exit status: an unresolvable issue or repo
  # answers a null node plus a NOT_FOUND error, and `gh` exits 1 on it.
  [ -n "$RAW" ] || fail issue-query
  ISSUE=$(printf '%s' "$RAW" | jq -c '.data.repository.issue // empty' 2>/dev/null) \
    || fail issue-query-shape
  if [ -z "$ISSUE" ]; then
    printf '%s' "$RAW" | jq -e 'any(.errors[]?; .type == "NOT_FOUND")' >/dev/null 2>&1 \
      && fail not-found
    fail issue-query
  fi
  printf '%s' "$ISSUE" | jq -c '.comments.nodes | if type == "array" then .[] else error end' \
    >> "$TMP/nodes" 2>/dev/null || fail issue-query-shape
  [ "$(printf '%s' "$ISSUE" | jq -r '.comments.pageInfo.hasNextPage')" = true ] || break
  CURSOR=$(printf '%s' "$ISSUE" | jq -r '.comments.pageInfo.endCursor')
done

CLAIM=$("$HERE/claim-issue.sh" "$REPO" "$N")
case "$CLAIM" in
  result=ERROR\ *) R="${CLAIM#*reason=}"; fail "claim-${R%% *}" ;;
  result=*) ;;
  *) fail claim-unknown ;;
esac
CLAIM_AT="${CLAIM#* at=}"; CLAIM_AT="${CLAIM_AT%% *}"

OP=$("$HERE/as-role.sh" --operator "$REPO" 2>/dev/null) || fail operator
case "$OP" in result=OK\ *login=?*) ;; *) fail operator ;; esac
OPERATOR="${OP#* login=}"; OPERATOR="${OPERATOR%% *}"

CLAIM_ID="${CLAIM#* claim=}"; CLAIM_ID="${CLAIM_ID%% *}"

# Into a variable first, so a jq failure part way prints no partial digest.
OUT=$(jq -rs -L "$HERE" --arg claim "${CLAIM#result=}" --arg claim_at "$CLAIM_AT" \
     --arg claim_id "$CLAIM_ID" --arg operator "$OPERATOR" --arg now "$NOW" '
  include "lib-review";
  def first_line: (.body // "") | split("\n")[0] | rtrimstr("\r");
  def lines_of: (.body // "") | split("\n") | map(rtrimstr("\r"));
  def login: (.author.login? // "ghost") | rtrimstr("[bot]");

  # Comments are ordered by position, never by time: two can share a second.
  [ to_entries[] | .value + { i: .key, first: (.value | first_line), who: (.value | login) } ] as $c
  | ([ $c[] | select(.first | startswith("Decision log:")) ]) as $rows
  | ([ $rows[].i ] | max // -1) as $last_row
  | ([ $rows[] | lines_of[] | select(startswith("**Question:**"))
       | scan("https://[^\\s)>\\]]+") ]) as $linked
  # The comment holding the claim line claim-issue.sh reports: its time, and a
  # `Claimed by` line carrying its id, as claim-issue.sh reads one.
  | ([ $c[] | select(.createdAt == $claim_at
                     and any(lines_of[]; test("^claimed by"; "i")
                             and ($claim_id == "none" or contains("(\($claim_id))")))) | .url ]
     | last) as $claim_url
  | ([ $c[] | . as $x | ($x | review_head) as $h
       | $x + { kind: $h.k } ]
     | group_by([.who, .kind]) | map(max_by(.i) | .url)) as $latest
  | [ $c[]
      | . as $x
      | (if (.first | test("^(claimed|released|handed over) by"; "i")) then
           (if .url == $claim_url then "skip-none" else "claims" end)
         elif .isMinimized then "minimized"
         elif ([$x | review_head] | length) > 0 then
           (if any($latest[]; . == $x.url) then "verdict" else "superseded" end)
         elif (.first | startswith("Decision log:")) then "row"
         elif (.first | startswith("Delegated question:")) then
           (if any($linked[]; . == $x.url) then "skip-none" else "question" end)
         elif .first == "Usage:" then "usage"
         elif .who == $operator and .i > $last_row then "operator"
         else "other" end) as $k
      | . + { k: $k } ] as $sorted
  | def of($k): $sorted[] | select(.k == $k);
    def count($k): [ of($k) ] | length;
    "claim \($claim | sub("^"; "state=")) url=\($claim_url // "none")",
    (of("row")
       | ([ lines_of[] | select(startswith("**Answer:**")) ] | first) as $a
       | "row \(.createdAt) \(.url) \(.first[:160])" + (if $a then " · \($a[:160])" else "" end)),
    (of("question") | "question \(.createdAt) \(.url) \(.first[:160])"),
    (of("verdict") | "verdict \(.createdAt) \(.url) \(.who) \(.first[:160])"),
    (of("operator") | "operator \(.createdAt) \(.url)"),
    (of("other") | "other \(.createdAt) \(.url) \(.who) \(.first[:80])"),
    "skipped minimized=\(count("minimized")) usage=\(count("usage")) superseded=\(count("superseded")) claims=\(count("claims"))",
    "result=OK now=\($now) comments=\($c | length) operator=\($operator)"
' "$TMP/nodes" 2>/dev/null) || fail issue-query-shape
printf '%s\n' "$OUT"
