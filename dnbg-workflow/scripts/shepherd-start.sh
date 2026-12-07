#!/usr/bin/env bash
# Everything a shepherd does before its first watch, for the `shepherd` skill:
# settle the issue's claim, point the PR's worktree at the author's push
# credential, and print the first watch call. Starts no watch.
#
#   shepherd-start.sh --pr=<PR URL> [--issue=<issue URL>…] --round-dir=<dir> \
#     [--stamp=<version>] [--label=<label>]
#
# Run it from a checkout of the PR's repo, any of its worktrees included.
#
#   ── arm ──
#   "<scripts>/watch-pr.sh" <owner/repo> <pr> <head> <since> "" --role=author --round-dir='<dir>' --last-verdict=
#   result=OK claim=own|claimed|none worktree=<path|none> head=<sha>
#
# - claim: every `--issue`, or without one every issue the PR closes, read with
#   claim-issue.sh before any is claimed. `OWN` passes, and `FOREIGN` with
#   `handed_over=1` is claimed, with `--stamp` and `--label` passed on. `claimed`
#   means this run claimed at least one, and `none` that there is no issue.
# - worktree: the linked worktree on the PR's branch, where
#   git-credential-as-role.sh --install then runs. None is created.
# - since: when the PR first went to review (lib-arm.sh), not the last commit's
#   date, so a shepherd replacing a dead one after a push misses nothing posted
#   since review began. It may see something already answered.
#
# Any other claim prints no watch call, and stderr names its issue:
#   result=STOP claim=<the claim-issue.sh line>
# Run again once the claim is this session's.
#
#   result=ERROR reason=bad-args|unsupported-forge|not-a-checkout|wrong-repo|pr-view|pr-view-shape|draft|credential
# Each but `credential` comes before anything is claimed. `credential` is the
# install's refusal, with its own lines on stderr. `draft` is a PR not out of
# draft now.
#
# The result line is always last, and the exit status 0.
#
# ⚠️ THE FORGE IS ASSUMED TO BE GITHUB: the `FORGE` guard
# below refuses any other forge.
set -euo pipefail
unset GH_TOKEN

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib-arm.sh
. "$HERE/lib-arm.sh"
# shellcheck source=./lib-checkout.sh
. "$HERE/lib-checkout.sh"

fail() { echo "result=ERROR reason=$1"; exit 0; }

PR_URL=""; ISSUES=(); ROUND_DIR=""; CLAIM_FLAGS=()
for arg in "$@"; do
  case "$arg" in
    --pr=*)        [ -z "$PR_URL" ] || fail bad-args; PR_URL="${arg#--pr=}" ;;
    --issue=*)     ISSUES+=("${arg#--issue=}") ;;
    --round-dir=*) ROUND_DIR="${arg#--round-dir=}" ;;
    --stamp=?*|--label=?*) CLAIM_FLAGS+=("$arg") ;;
    *)             fail bad-args ;;
  esac
done
[[ $PR_URL =~ ^https://github\.com/([^/[:space:]]+/[^/[:space:]]+)/pull/([1-9][0-9]*)$ ]] || fail bad-args
REPO=${BASH_REMATCH[1]}; PR=${BASH_REMATCH[2]}
ISSUE_RE='^https://github\.com/([^/[:space:]]+/[^/[:space:]]+)/issues/([1-9][0-9]*)$'
for url in ${ISSUES[@]+"${ISSUES[@]}"}; do [[ $url =~ $ISSUE_RE ]] || fail bad-args; done
case "$ROUND_DIR" in '') fail bad-args ;; /*) ;; *) ROUND_DIR="$PWD/$ROUND_DIR" ;; esac

FORGE="${FORGE:-github}"
[ "$FORGE" = github ] || fail unsupported-forge

MAIN=$(main_worktree) || true
[ -n "$MAIN" ] || fail not-a-checkout
rc=0; origin_is "$MAIN" "$REPO" || rc=$?
case $rc in 0) ;; 2) fail not-a-checkout ;; *) fail wrong-repo ;; esac

# shellcheck disable=SC2016  # GraphQL variables, not shell ones
QUERY='query($owner: String!, $name: String!, $number: Int!) {
  repository(owner: $owner, name: $name) {
    pullRequest(number: $number) {
      headRefOid headRefName isDraft '"$READY_FIELDS"'
      closingIssuesReferences(first: 50) { nodes { url } }
    }
  }
}'
J=$(gh api graphql -F owner="${REPO%%/*}" -F name="${REPO#*/}" -F number="$PR" \
      -f query="$QUERY" 2>/dev/null) || fail pr-view
# The PR's four fields on one line, then a line per issue it closes.
FIELDS=$(printf '%s' "$J" | jq -r "$READY_JQ"'
  .data.repository.pullRequest
  | ([.headRefOid, .headRefName, .isDraft, first_ready] | map(tostring) | join("\u001f")),
    .closingIssuesReferences.nodes[].url' 2>/dev/null) || fail pr-view-shape
{
  IFS=$'\x1f' read -r HEAD BRANCH DRAFT SINCE
  CLOSES=()
  while IFS= read -r url; do CLOSES+=("$url"); done
} <<<"$FIELDS"
[[ $HEAD =~ ^[0-9a-f]{40}$ && -n $BRANCH && $SINCE =~ ^[0-9]{4}-[0-9T:-]+Z$ ]] || fail pr-view-shape
[ "$DRAFT" = false ] || fail draft
[ "${#ISSUES[@]}" -gt 0 ] || ISSUES=(${CLOSES[@]+"${CLOSES[@]}"})

stop() {  # <issue URL> <claim-issue.sh line>
  echo "shepherd-start.sh: the claim on $1 is not settled" >&2
  echo "result=STOP claim=$2"
  exit 0
}
claim_issue() {  # <issue URL> [<flag>…]
  [[ $1 =~ $ISSUE_RE ]] || { echo "result=ERROR reason=bad-args"; return 0; }
  shift
  "$HERE/claim-issue.sh" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" --as=author "$@"
}
CLAIM=none; HANDED=()
for url in ${ISSUES[@]+"${ISSUES[@]}"}; do
  line=$(claim_issue "$url")
  case "$line" in
    "result=OWN "*) CLAIM=own ;;
    "result=FOREIGN "*" handed_over=1 "*) HANDED+=("$url") ;;
    *) stop "$url" "$line" ;;
  esac
done
for url in ${HANDED[@]+"${HANDED[@]}"}; do
  line=$(claim_issue "$url" --claim ${CLAIM_FLAGS[@]+"${CLAIM_FLAGS[@]}"})
  case "$line" in "result=OK "*) CLAIM=claimed ;; *) stop "$url" "$line" ;; esac
done

WORKTREE=none
IFS=$'\t' read -r gone path < <(worktree_on "$MAIN" "$BRANCH") || true
if [ "${gone:-}" = 0 ]; then
  WORKTREE=$path
  line=$("$HERE/git-credential-as-role.sh" --install author "$WORKTREE")
  case "$line" in "result=OK "*) ;; *) printf '%s\n' "$line" >&2; fail credential ;; esac
fi

print_first_arm "$HERE" "$REPO" "$PR" "$HEAD" "$SINCE" "$ROUND_DIR"
echo "result=OK claim=$CLAIM worktree=$WORKTREE head=$HEAD"
