#!/usr/bin/env bash
# Post one review as the reviewer bot, pinned to the commit that was read, from
# `reviewer`'s "Post the review". The caller writes every word and picks the
# verdict.
#
#   post-review.sh <owner/repo> <pr> --sha=<40-char head> --event=approve|request-changes \
#     --body=<file> [--inline=<json file>] [--stamp=<version>] [--round-dir=<dir>]
#
# `--inline` is a JSON array of `{path, line, side?, body_file}`, `side` being
# RIGHT unless given. An inline comment holds the merge, so it is refused with
# `approve`. A `reviewed-sha` comment is appended to the body, and `--stamp`'s
# version comment after it. `--round-dir`, for a reviewer with no watch on the
# PR yet, prints its first watch call above the result:
#   ── arm ──
#   "<scripts>/watch-pr.sh" <owner/repo> <pr> <sha> <submitted_at> <slug> --role=reviewer --round-dir='<dir>' --last-verdict=
#
# The result line is always last, and the exit status 0:
#   result=OK url=<review URL> state=<state> login=<login> submitted_at=<iso> recovered=0|1
#   result=HEAD_MOVED head=<sha>                     # nothing posted
#   result=ERROR reason=bad-args|unsupported-forge|role|pr-view|bad-line|post
#                                                    # nothing posted; stderr says why
#   result=ERROR reason=server before=<id,…|none>    # it may have posted
#   result=ERROR reason=wrong-login url=<review URL> # posted, not as the bot
#
# `role` is the role resolver refusing, `pr-view` a failed read before the POST,
# `bad-line` GitHub's 422 for an inline comment outside the diff, and `post` any
# other 4xx.
#
# A 5xx or a lost response can follow a POST that succeeded (observed on a 502),
# so it is never retried here. The bot's reviews are listed again for up to 30
# seconds, and one whose id was not there before the POST, with this
# `reviewed-sha` and state, is this one: `recovered=1`. Ids rather than times,
# so no clock is compared with GitHub's. `before` is the bot's review ids from
# before the POST.
#
# ⚠️ THE FORGE IS ASSUMED TO BE GITHUB: the `FORGE` guard
# below refuses any other forge.
set -euo pipefail
unset GH_TOKEN

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib-role.sh
. "$HERE/lib-role.sh"

fail() { echo "result=ERROR reason=$1"; exit 0; }
bad_args() { echo "post-review.sh: $1" >&2; fail bad-args; }
has_text() { [ -f "$1" ] && [ -r "$1" ] && grep -q '[^[:space:]]' "$1"; }

REPO=""; PR=""; SHA=""; EVENT=""; BODY=""; INLINE=""; STAMP=""; ROUND_DIR=""
pos=0
for arg in "$@"; do
  [[ ! $arg =~ ^--[a-z-]+=$ ]] || bad_args "${arg%=} needs a value"
  case "$arg" in
    --sha=*)       SHA="${arg#*=}" ;;
    --event=*)     EVENT="${arg#*=}" ;;
    --body=*)      BODY="${arg#*=}" ;;
    --inline=*)    INLINE="${arg#*=}" ;;
    --stamp=*)     STAMP="${arg#*=}" ;;
    --round-dir=*) ROUND_DIR="${arg#*=}" ;;
    --*) bad_args "unknown argument: $arg" ;;
    *) pos=$(( pos + 1 ))
       case $pos in 1) REPO="$arg" ;; 2) PR="$arg" ;; *) bad_args "unexpected argument: $arg" ;; esac ;;
  esac
done
case "$REPO" in */*/*) bad_args "the repo is owner/name: $REPO" ;; ?*/?*) ;; *) bad_args "the repo is owner/name: $REPO" ;; esac
case "$PR" in ''|*[!0-9]*) bad_args "the PR is a number: $PR" ;; esac
[[ $SHA =~ ^[0-9a-f]{40}$ ]] || bad_args "--sha is the full 40-character SHA: $SHA"
case "$EVENT" in
  approve)         EVENT=APPROVE;         STATE=APPROVED ;;
  request-changes) EVENT=REQUEST_CHANGES; STATE=CHANGES_REQUESTED ;;
  *) bad_args "--event is approve or request-changes: $EVENT" ;;
esac
has_text "$BODY" || bad_args "--body is empty or unreadable: $BODY"
[[ $STAMP =~ ^[0-9A-Za-z.+-]*$ ]] || bad_args "--stamp is a version: $STAMP"
case "$ROUND_DIR" in /*|'') ;; *) ROUND_DIR="$PWD/$ROUND_DIR" ;; esac

COMMENTS='[]'
if [ -n "$INLINE" ]; then
  [ "$EVENT" = REQUEST_CHANGES ] || bad_args "an inline comment holds the merge, so --inline needs --event=request-changes"
  ENTRIES=$(jq -ces 'select(length == 1) | .[0] | select(type == "array" and all(.[]; type == "object"
      and (keys - ["path", "line", "side", "body_file"] == [])
      and (.path | type == "string" and . != "")
      and (.line | type == "number" and . >= 1 and . == floor)
      and (.side // "RIGHT" | IN("LEFT", "RIGHT"))
      and (.body_file | type == "string")))' "$INLINE") \
    || bad_args "--inline is a JSON array of {path, line, side?, body_file}: $INLINE"
  for (( i = 0; i < $(jq length <<<"$ENTRIES"); i++ )); do
    FILE=$(jq -r ".[$i].body_file" <<<"$ENTRIES")
    has_text "$FILE" || bad_args "an inline body_file is empty or unreadable: $FILE"
    COMMENTS=$(jq -c --argjson e "$(jq -c ".[$i]" <<<"$ENTRIES")" --rawfile body "$FILE" \
      '. + [{path: $e.path, line: $e.line, side: ($e.side // "RIGHT"), body: $body}]' <<<"$COMMENTS")
  done
fi

FORGE="${FORGE:-github}"
[ "$FORGE" = github ] || { echo "post-review.sh: FORGE=$FORGE; only github is implemented" >&2; fail unsupported-forge; }

shq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

SLUG=$(role_login reviewer "$REPO")
[ -n "$SLUG" ] || fail role
SLUG="${SLUG%\[bot\]}"
LOGIN="${SLUG}[bot]"

bot_reviews() {  # -> a JSON array of the bot's reviews
  gh api --paginate "repos/$REPO/pulls/$PR/reviews?per_page=100" \
    | jq -cs --arg login "$LOGIN" 'add // [] | map(select(.user.login == $login))'
}

# Listed before the head is read, so the head check is the last thing before
# the POST.
BEFORE=$(bot_reviews | jq -c 'map(.id)') || fail pr-view
[ -n "$BEFORE" ] || fail pr-view
HEAD=$(gh pr view "$PR" --repo "$REPO" --json headRefOid --jq .headRefOid) || fail pr-view
[[ $HEAD =~ ^[0-9a-f]{40}$ ]] || { echo "post-review.sh: the PR's head read as '$HEAD'" >&2; fail pr-view; }
[ "$HEAD" = "$SHA" ] || { echo "result=HEAD_MOVED head=$HEAD"; exit 0; }

PAYLOAD=$(jq --arg sha "$SHA" --arg event "$EVENT" --arg stamp "$STAMP" \
    --rawfile body "$BODY" '
  {commit_id: $sha, event: $event, comments: .,
   body: ($body + "\n<!-- reviewed-sha: \($sha) -->\n"
          + if $stamp == "" then "" else "<!-- dnbg-workflow \($stamp) -->\n" end)}' <<<"$COMMENTS")

finish() {  # <review JSON> <recovered>
  local url state login at
  IFS=$'\t' read -r url state login at \
    < <(jq -r '[.html_url, .state, .user.login, .submitted_at] | @tsv' <<<"$1")
  [ "$login" = "$LOGIN" ] || fail "wrong-login url=$url"
  if [ -n "$ROUND_DIR" ]; then
    printf '── arm ──\n"%s/watch-pr.sh" %s %s %s %s %s --role=reviewer --round-dir=%s --last-verdict=\n' \
      "$HERE" "$REPO" "$PR" "$SHA" "$at" "$SLUG" "$(shq "$ROUND_DIR")"
  fi
  echo "result=OK url=$url state=$state login=$login submitted_at=$at recovered=$2"
  exit 0
}

ERR=$(mktemp); trap 'rm -f "$ERR"' EXIT
POSTED=0
OUT=$("$HERE/as-role.sh" reviewer "$REPO" -- \
  gh api "repos/$REPO/pulls/$PR/reviews" --input - <<<"$PAYLOAD" 2>"$ERR") || POSTED=$?
cat "$ERR" >&2
if [ "$POSTED" = 0 ]; then
  # Anything but a review here is a response that was lost on the way.
  if jq -e '.html_url and .state and .user.login and .submitted_at' <<<"$OUT" >/dev/null 2>&1; then
    finish "$OUT" 0
  fi
else
  # On an HTTP error gh prints GitHub's answer, which names the cause, on stdout.
  [ -z "$OUT" ] || printf '%s\n' "$OUT" >&2
  ! grep -q '^as-role\.sh: result=ERROR' "$ERR" || fail role
  if grep -q '(HTTP 422)' "$ERR" && grep -qE '(Line|Path) could not be resolved' <<<"$OUT"; then
    fail bad-line
  fi
  ! grep -q '(HTTP 4[0-9][0-9])' "$ERR" || fail post
fi

STOP=$(( $(date +%s) + 30 ))
while :; do
  # A failed listing is a miss like an empty one: the next try or the result
  # below covers both.
  FOUND=$(bot_reviews | jq -c --argjson before "$BEFORE" --arg sha "$SHA" --arg state "$STATE" '
    map(select(.state == $state and (.id | IN($before[]) | not)
               and ((.body // "") | contains("<!-- reviewed-sha: \($sha) -->"))))
    | last // empty') || FOUND=""
  [ -z "$FOUND" ] || finish "$FOUND" 1
  [ $(( $(date +%s) + 5 )) -le "$STOP" ] || break
  sleep 5
done
fail "server before=$(jq -r 'map(tostring) | join(",") | if . == "" then "none" else . end' <<<"$BEFORE")"
