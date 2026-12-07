#!/usr/bin/env bash
# The cleanup after a PR merges, from `git-workflow`'s `references/post-merge.md`.
#
#   post-merge.sh <owner/repo> <pr> [--retrospective]
#
# Run it from the repo's checkout; the git steps run in its main worktree,
# whichever of its worktrees the call is made from. It reads the PR's state, and
# unless it is MERGED removes nothing and prints one line, then exits 0:
#   result=NOT-MERGED state=<OPEN|CLOSED> auto_merge=<scheduled|none>
#
# On MERGED it runs five steps, each printing one line, then a result line:
#   step=worktree result=removed|absent|failed path=<path|none>
#   step=switch result=ok|failed branch=<default branch>
#   step=pull result=ok|failed|skipped
#   step=branch result=deleted|absent|failed flag=<-D|-d>
#   step=remote result=deleted|absent|by-repo|fork|failed
#   result=OK pr=<n> branch=<head branch>
#   result=FAILED failed=<step,…> pr=<n> branch=<head branch>
#
# - worktree: the worktree that has the PR's head branch checked out, found
#   with `git worktree list --porcelain` because the worktree root is
#   configurable and the option reaches no script an agent runs. None is
#   `absent`; one whose directory is already gone is pruned and also `absent`.
# - switch, pull: the main worktree onto the default branch, then
#   `git pull --ff-only --prune`. The pull is `skipped` when the switch failed,
#   since it would fast-forward the wrong branch.
# - branch: the local branch, with `-D` where the repo allows squash or rebase
#   merges (either leaves the branch's tip outside the base's ancestry, so `-d`
#   refuses) and `-d` otherwise. A local tip that is neither the PR's head
#   commit nor an ancestor of it is kept and `failed`: it holds commits the PR
#   does not, or is another branch of the same name. A tip behind the head, as
#   GitHub's "Update branch" leaves it, is deleted; the head is fetched from
#   `refs/pull/<pr>/head` first, since a squash merge leaves it unfetched.
# - remote: `by-repo` where `delete_branch_on_merge` is on, `fork` where the
#   head branch lives in another repo, else deleted as the author role through
#   as-role.sh, which pushed it; a branch already gone is `absent`.
#
# With `--retrospective`, what `write-retrospective.sh --begin` prints comes
# under `── retrospective ──`, right before the result line, on MERGED and on
# `NOT-MERGED state=CLOSED`, the two that can end the author's work. It is the
# caller's to pass, when retrospectives are on: plugin options reach hooks only.
#
# Each step runs even when an earlier one failed, wherever it still can, so a
# failed pull still deletes the branch. Git's own errors go to stderr.
#
#   result=ERROR reason=bad-args|unsupported-forge|not-a-checkout|wrong-repo|pr-query|repo-query
#
# `wrong-repo` is a checkout whose `origin` is not <owner/repo>, compared
# without case as GitHub does; nothing ran.
#
# ⚠️ THE FORGE IS ASSUMED TO BE GITHUB: the `FORGE` guard
# below refuses any other forge.
set -euo pipefail
unset GH_TOKEN

HERE="$(cd "$(dirname "$0")" && pwd)"

fail() { echo "result=ERROR reason=$1"; exit 0; }

REPO="${1:-}"; PR="${2:-}"; RETROSPECTIVE=0
case "$#:${3:-}" in
  2:) ;;
  3:--retrospective) RETROSPECTIVE=1 ;;
  *) fail bad-args ;;
esac
case "$REPO" in */*/*|/*|*/) fail bad-args ;; */*) ;; *) fail bad-args ;; esac
case "$PR" in ''|*[!0-9]*) fail bad-args ;; esac

FORGE="${FORGE:-github}"
[ "$FORGE" = github ] || fail unsupported-forge

retrospective() {
  [ "$RETROSPECTIVE" = 1 ] || return 0
  printf '── retrospective ──\n'
  "$HERE/write-retrospective.sh" --begin
}

# The main worktree is the first entry git lists.
MAIN=$(git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p') || true
[ -n "$MAIN" ] || fail not-a-checkout
ORIGIN=$(git -C "$MAIN" remote get-url origin 2>/dev/null) || fail not-a-checkout
# https://github.com/o/r(.git), ssh://git@github.com/o/r.git, git@github.com:o/r.git
ORIGIN=${ORIGIN%.git}; ORIGIN=${ORIGIN%/}
ORIGIN_NAME=${ORIGIN##*/}; ORIGIN=${ORIGIN%/*}; ORIGIN_OWNER=${ORIGIN##*[/:]}
lower() { printf '%s' "$1" | tr '[:upper:]' '[:lower:]'; }
[ "$(lower "$ORIGIN_OWNER/$ORIGIN_NAME")" = "$(lower "$REPO")" ] || fail wrong-repo

PRJSON=$(gh pr view "$PR" --repo "$REPO" --json state,autoMergeRequest,headRefName,headRefOid,isCrossRepository 2>/dev/null) || fail pr-query
# A separator that is not whitespace, since `read` folds adjacent whitespace
# ones and an empty field would shift the rest into its place.
IFS=$'\x1f' read -r STATE AUTO BRANCH HEAD_OID CROSS < <(printf '%s' "$PRJSON" | jq -r '
  [.state, (if .autoMergeRequest == null then "none" else "scheduled" end),
   .headRefName, .headRefOid, .isCrossRepository] | map(tostring) | join("\u001f")' 2>/dev/null) || fail pr-query
[ -n "$HEAD_OID" ] || fail pr-query
case "$STATE" in OPEN|CLOSED|MERGED) ;; *) fail pr-query ;; esac
[ -n "$BRANCH" ] || fail pr-query
if [ "$STATE" != MERGED ]; then
  [ "$STATE" != CLOSED ] || retrospective
  echo "result=NOT-MERGED state=$STATE auto_merge=$AUTO"
  exit 0
fi

SETTINGS=$(gh api "repos/$REPO" --jq '[.default_branch, (.allow_squash_merge or .allow_rebase_merge), .delete_branch_on_merge] | @tsv' 2>/dev/null) || fail repo-query
IFS=$'\t' read -r DEFAULT REWRITES DELETE_ON_MERGE <<< "$SETTINGS"
[ -n "$DEFAULT" ] || fail repo-query

FAILED=()

# The worktree: every entry after the main one, as `<path>\t<branch ref>\t<prunable 0|1>`.
WT=""; WT_GONE=0
while IFS=$'\t' read -r path ref gone; do
  [ "$ref" = "refs/heads/$BRANCH" ] || continue
  WT=$path; WT_GONE=$gone
done < <(git -C "$MAIN" worktree list --porcelain | awk '
  /^worktree / { if (n++) print p "\t" r "\t" g; p = substr($0, 10); r = ""; g = 0 }
  /^branch /   { r = substr($0, 8) }
  /^prunable/  { g = 1 }
  END          { if (n > 1) print p "\t" r "\t" g }' | tail -n +2)
if [ -z "$WT" ]; then
  echo "step=worktree result=absent path=none"
elif [ "$WT_GONE" = 1 ]; then
  git -C "$MAIN" worktree prune >&2 || true
  echo "step=worktree result=absent path=$WT"
elif git -C "$MAIN" worktree remove "$WT" >&2; then
  echo "step=worktree result=removed path=$WT"
else
  echo "step=worktree result=failed path=$WT"; FAILED+=(worktree)
fi

if git -C "$MAIN" switch "$DEFAULT" >&2; then
  echo "step=switch result=ok branch=$DEFAULT"
  if git -C "$MAIN" pull --ff-only --prune >&2; then
    echo "step=pull result=ok"
  else
    echo "step=pull result=failed"; FAILED+=(pull)
  fi
else
  echo "step=switch result=failed branch=$DEFAULT"; FAILED+=(switch)
  echo "step=pull result=skipped"
fi

in_pr_head() {  # <commit> -> 0 when it is the PR's head or an ancestor of it
  [ "$1" = "$HEAD_OID" ] && return 0
  git -C "$MAIN" cat-file -e "$HEAD_OID^{commit}" 2>/dev/null ||
    git -C "$MAIN" fetch -q origin "refs/pull/$PR/head" >&2 || return 1
  git -C "$MAIN" merge-base --is-ancestor "$1" "$HEAD_OID"
}
FLAG=-d; [ "$REWRITES" = true ] && FLAG=-D
if ! git -C "$MAIN" show-ref --verify --quiet "refs/heads/$BRANCH"; then
  echo "step=branch result=absent flag=$FLAG"
elif ! in_pr_head "$(git -C "$MAIN" rev-parse "refs/heads/$BRANCH")"; then
  echo "post-merge.sh: local $BRANCH holds commits the PR's head $HEAD_OID does not; kept" >&2
  echo "step=branch result=failed flag=$FLAG"; FAILED+=(branch)
elif git -C "$MAIN" branch "$FLAG" "$BRANCH" >&2; then
  echo "step=branch result=deleted flag=$FLAG"
else
  echo "step=branch result=failed flag=$FLAG"; FAILED+=(branch)
fi

# The branch name in a URL path, where git allows characters such as `#`.
REF_PATH=$(jq -rn --arg b "$BRANCH" '$b | @uri')
remote_left() {  # -> 0 when the head branch still exists on the forge
  local n
  n=$(gh api "repos/$REPO/git/matching-refs/heads/$REF_PATH" \
        --jq "[.[] | select(.ref == \"refs/heads/\" + $(jq -n --arg b "$BRANCH" '$b'))] | length" 2>/dev/null) || return 0
  [ "$n" != 0 ]
}
if [ "$DELETE_ON_MERGE" = true ]; then
  echo "step=remote result=by-repo"
elif [ "$CROSS" = true ]; then
  echo "step=remote result=fork"
elif "$HERE/as-role.sh" author "$REPO" -- \
       gh api -X DELETE "repos/$REPO/git/refs/heads/$REF_PATH" >/dev/null 2>&1; then
  # The pull's --prune ran before the branch was gone.
  git -C "$MAIN" update-ref -d "refs/remotes/origin/$BRANCH" 2>/dev/null || true
  echo "step=remote result=deleted"
elif ! remote_left; then
  echo "step=remote result=absent"
else
  echo "step=remote result=failed"; FAILED+=(remote)
fi

retrospective
if [ "${#FAILED[@]}" -eq 0 ]; then
  echo "result=OK pr=$PR branch=$BRANCH"
else
  echo "result=FAILED failed=$(IFS=,; echo "${FAILED[*]}") pr=$PR branch=$BRANCH"
fi
