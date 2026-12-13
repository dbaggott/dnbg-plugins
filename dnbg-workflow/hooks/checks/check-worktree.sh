#!/usr/bin/env bash
# Check before a file edit: deny one on a tracked file in the main checkout of
# a covered repo, forcing the worktree + draft PR flow from the git-workflow
# skill.
#
# Input and exits are the hook adapters' (adapters/claude.sh): exit 0 allows,
# DNBG_DENY denies with the reason on stdout.

set -e
# shellcheck source=../lib.sh
. "$(dirname "$0")/../lib.sh"

[ "${DNBG_HOOK_CAPABILITY:-}" = file-edit ] || exit 0

FILE_PATH=${DNBG_HOOK_FILE:-}
[ -z "$FILE_PATH" ] && exit 0

DIR=$(dirname "$FILE_PATH")
[ -d "$DIR" ] || exit 0

# Inside any git repo?
REPO_ROOT=$(git -C "$DIR" rev-parse --show-toplevel 2>/dev/null) || exit 0

ORIGIN=$(git -C "$REPO_ROOT" remote get-url origin 2>/dev/null) || exit 0
remote_is_covered "$ORIGIN" || exit 0

# Worktrees have `.git` as a regular file (containing `gitdir: ...`); the main
# checkout has `.git` as a directory. If it's a file, we're in a worktree — allow.
[ -f "$REPO_ROOT/.git" ] && exit 0

# Main checkout. Allow brand-new untracked files; block edits to tracked ones.
#
# git answers both halves at once: `--error-unmatch` fails on an untracked path,
# and `--full-name` names a tracked one relative to the repo root however the
# argument was spelled. Ask rather than strip `$REPO_ROOT` off the front: the
# payload carries the path as the caller spelled it while `--show-toplevel`
# resolves symlinks, so the two disagree whenever the repo is reached through
# one — and every path in the message below is built from this value.
#
# `-z` is what keeps a name with a quote, a tab or a non-ASCII byte in it from
# arriving C-quoted; `core.quotePath` would cover only the last of those. It
# costs the exit status, so emptiness is the untracked test — `--error-unmatch`
# prints nothing when it fails — and `tr` drops the trailing NUL that bash 5
# otherwise warns about on stderr, which is where the block message goes.
REL_PATH=$(git -C "$REPO_ROOT" \
  ls-files -z --full-name --error-unmatch -- "$FILE_PATH" 2>/dev/null | tr -d '\000')
[ -n "$REL_PATH" ] || exit 0

# Resolved rather than hard-coded: an operator who moved the worktree root would
# otherwise be handed a `git worktree add` naming a directory the rest of the
# session is told not to use, and told to retry the edit at a path that will
# never exist. A block message is only worth printing if it is runnable.
WORKTREE_PATH=$(option worktree_path)

cat <<EOF
BLOCKED by dnbg-workflow:check-worktree — a file edit on a tracked file in the
main checkout of a covered repo.

  Repo: $REPO_ROOT
  File: $REL_PATH

Per the git-workflow skill, code changes must go through a worktree + draft PR.
Create one (from inside the main checkout):

  git fetch origin
  git worktree add $WORKTREE_PATH/<branch-name> -b <branch-name> origin/<default-branch>

Then retry the edit against:

  $REPO_ROOT/$WORKTREE_PATH/<branch-name>/$REL_PATH
EOF
exit "$DNBG_DENY"
