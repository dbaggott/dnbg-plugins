#!/usr/bin/env bash
# Merges a PR, as merge-command.sh would compose the merge from GitHub's state
# now, and only when that merge works now. For the operator's Merge button in
# dnbg-inbox: agents never run it, as they never merge.
#
#   merge-pr.sh --pr=<PR URL>
#
# Prints merge-command.sh's `pr=` line, then one result, and exits 0:
#   result=MERGED       a `plain` merge, made
#   result=AUTO-MERGE   an `auto` merge: auto-merge is on, and GitHub merges
#                       once required checks pass
#   result=QUEUED       a `stack` merge: GitHub accepted the asynchronous merge,
#                       which this does not wait for
#   result=NOT-READY    anything not `ready=now`; nothing was merged
#   result=ERROR reason=merge-failed   GitHub refused the merge, as it does
#                                      when the head moved since it was read
# A failed read prints one line alone, as merge-command.sh does:
#   result=ERROR reason=bad-args|unsupported-forge|repo-query|pr-state|pr-verdict|stack-read
#
# It runs under the operator's own `gh` login, and runs the merge from the
# fields lib-merge.sh returns, never from composed command text.
#
# ⚠️ THE FORGE IS ASSUMED TO BE GITHUB: the `FORGE` guard
# below refuses any other forge.
set -euo pipefail
unset GH_TOKEN

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib-merge.sh
. "$HERE/lib-merge.sh"

fail() { echo "result=ERROR reason=$1"; exit 0; }

METHOD=""; ACCEPT_UNKNOWN=0
[ "$#" -eq 1 ] && [[ "$1" == --pr=* ]] && [[ "${1#--pr=}" =~ $PR_URL ]] || fail bad-args
URL="${1#--pr=}"

FORGE="${FORGE:-github}"
[ "$FORGE" = github ] || fail unsupported-forge

compose_merge "$URL"
merge_pr_line "$URL"
if [ "$READY" != now ]; then
  echo "result=NOT-READY"
  exit 0
fi
# Each merge is pinned to the head assessed, so a push since then is refused.
case "$FORM" in
  plain) pr_merge_args; MERGE_ARGS+=(--match-head-commit "$HEAD"); result=MERGED ;;
  auto)  pr_merge_args; MERGE_ARGS+=(--match-head-commit "$HEAD"); result="AUTO-MERGE" ;;
  stack) merge_async_args; result=QUEUED ;;
esac
# GitHub's answer is not this script's output; its error goes to stderr.
gh "${MERGE_ARGS[@]}" >/dev/null || fail merge-failed
echo "result=$result"
