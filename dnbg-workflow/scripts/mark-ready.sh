#!/usr/bin/env bash
# Mark a PR ready for review and print the author's first watch call, from
# `git-workflow`'s `references/review-rounds.md`, "Watching for the first
# review". Starts no watch, so the line can be run in a later turn.
#
#   mark-ready.sh <owner/repo> <pr> --round-dir=<dir> [--retrospective]
#
# A draft is marked ready as the author role, through as-role.sh. Then:
#   ── arm ──
#   "<scripts>/watch-pr.sh" <owner/repo> <pr> <head> <since> "" --role=author --round-dir='<dir>' --last-verdict=
#   ── retrospective ──                    # --retrospective only
#   <what `write-retrospective.sh --begin` prints>
#   result=OK head=<sha> was_draft=0|1
#
# `since` follows the first-arm rule in watch-issue.sh's header. On a draft it
# is this script's clock, read before the PR is marked ready. A PR already out
# of draft was ready before this run, so its review responds to the last push:
# `since` is the last commit's `committedDate`, which is no later than that.
#
# The result line is always last, and the exit status 0:
#   result=ERROR reason=bad-args|unsupported-forge|pr-view|ready
#   result=ERROR reason=pr-view marked_ready=1
#
# `ready` is `gh pr ready` or the role resolver failing, with its message on
# stderr. `marked_ready=1` is a failed read after this run marked the PR ready:
# run again at once, the script prints the line, as for a PR already out of
# draft. A line lost later is rebuilt with watch-arm.sh, since a commit pushed
# after a review would put `since` past it.
#
# `--retrospective` is the caller's to pass, when retrospectives are on: plugin
# options reach hooks only.
#
# ⚠️ THE FORGE IS ASSUMED TO BE GITHUB: the `FORGE` guard
# below refuses any other forge.
set -euo pipefail
unset GH_TOKEN

HERE="$(cd "$(dirname "$0")" && pwd)"

fail() { echo "result=ERROR reason=$1"; exit 0; }

REPO=""; PR=""; ROUND_DIR=""; RETROSPECTIVE=0
pos=0
for arg in "$@"; do
  case "$arg" in
    --round-dir=*)   ROUND_DIR="${arg#--round-dir=}" ;;
    --retrospective) RETROSPECTIVE=1 ;;
    --*)             fail bad-args ;;
    *) pos=$(( pos + 1 ))
       case $pos in 1) REPO="$arg" ;; 2) PR="$arg" ;; *) fail bad-args ;; esac ;;
  esac
done
case "$REPO" in */*/*) fail bad-args ;; ?*/?*) ;; *) fail bad-args ;; esac
case "$PR" in ''|*[!0-9]*) fail bad-args ;; esac
case "$ROUND_DIR" in '') fail bad-args ;; /*) ;; *) ROUND_DIR="$PWD/$ROUND_DIR" ;; esac

FORGE="${FORGE:-github}"
[ "$FORGE" = github ] || fail unsupported-forge

shq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

SINCE=$(date -u +%Y-%m-%dT%H:%M:%SZ)
MARKED=""
DRAFT=$(gh pr view "$PR" --repo "$REPO" --json isDraft --jq .isDraft 2>/dev/null) || fail pr-view
case "$DRAFT" in
  true)
    "$HERE/as-role.sh" author "$REPO" -- gh pr ready "$PR" --repo "$REPO" >&2 || fail ready
    MARKED=" marked_ready=1" ;;
  false) ;;
  *) fail pr-view ;;
esac

READ=$(gh pr view "$PR" --repo "$REPO" --json headRefOid,commits \
  --jq '"\(.headRefOid) \(.commits[-1].committedDate)"' 2>/dev/null) || fail "pr-view$MARKED"
[[ $READ =~ ^([0-9a-f]{40})\ ([0-9]{4}-[0-9T:-]+Z)$ ]] || fail "pr-view$MARKED"
HEAD=${BASH_REMATCH[1]}
[ -n "$MARKED" ] || SINCE=${BASH_REMATCH[2]}

printf '── arm ──\n"%s/watch-pr.sh" %s %s %s %s "" --role=author --round-dir=%s --last-verdict=\n' \
  "$HERE" "$REPO" "$PR" "$HEAD" "$SINCE" "$(shq "$ROUND_DIR")"
if [ "$RETROSPECTIVE" = 1 ]; then
  printf '── retrospective ──\n'
  "$HERE/write-retrospective.sh" --begin
fi
WAS_DRAFT=0; [ -z "$MARKED" ] || WAS_DRAFT=1
echo "result=OK head=$HEAD was_draft=$WAS_DRAFT"
