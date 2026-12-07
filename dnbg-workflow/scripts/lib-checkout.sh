#!/usr/bin/env bash
# The local checkout of a repo and its worktrees. Sourced, never executed.

# The main worktree of the checkout the caller stands in, whichever of its
# worktrees that is; nothing outside a checkout. It is the first entry git lists.
main_worktree() {
  git worktree list --porcelain 2>/dev/null | sed -n '1s/^worktree //p'
}

# Whether the checkout's `origin` is <owner/repo>, compared without case as
# GitHub does. Returns 2 when it has no `origin`.
# https://github.com/o/r(.git), ssh://git@github.com/o/r.git, git@github.com:o/r.git
origin_is() {  # <main worktree> <owner/repo>
  local url name
  url=$(git -C "$1" remote get-url origin 2>/dev/null) || return 2
  url=${url%.git}; url=${url%/}
  name=${url##*/}; url=${url%/*}
  [ "$(printf '%s' "${url##*[/:]}/$name" | tr '[:upper:]' '[:lower:]')" \
    = "$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')" ]
}

# The linked worktree that has <branch> checked out, as `<gone 0|1>\t<path>`,
# gone being a directory that no longer exists; nothing when there is none. The
# main worktree is never one.
worktree_on() {  # <main worktree> <branch>
  git -C "$1" worktree list --porcelain | WANT="refs/heads/$2" awk '
    function entry() { if (n > 1 && r == ENVIRON["WANT"]) print g "\t" p }
    /^worktree / { entry(); n++; p = substr($0, 10); r = ""; g = 0 }
    /^branch /   { r = substr($0, 8) }
    /^prunable/  { g = 1 }
    END          { entry() }'
}
