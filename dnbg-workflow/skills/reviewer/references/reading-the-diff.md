# Reviewer: reads beyond the diff

Part of the `reviewer` skill. `SKILL.md`'s step 2, "Read the diff", sends you
here when the diff alone cannot answer the review: a feature changed or removed,
an absence to confirm, a patch for one file, more than a couple of questions of
the tree, a changed set derived locally, or a tree that has to run.

## Sweep a changed feature before reading the diff

**When the PR changes, gates, or removes an existing feature, sweep the
feature's identifier families across the head SHA before reading the diff.**
The call site the author's own sweep missed sits in the file that *didn't*
change, so no diff shows it. One `grep` per family — flag names, JSON fields,
struct fields, file extensions, fixtures — and it scopes every read after it.

## An absence criterion

**An absence criterion inverts the `changeType` split.** When the ask is that
something no longer appears *anywhere* — a sweep, a removal, a deprecation — the
diff cannot answer it: it shows what moved, never what remains. Read the full
files in scope at the head SHA, however long, and re-test "we checked the rest
and it's clean" rather than taking it on trust.

## One file's patch

**`gh pr diff` takes no pathspec** — `gh pr diff <n> --repo <repo> -- <path>`
fails with `accepts at most 1 arg(s)`. Filter the per-file patches instead:

```bash
gh api "repos/<repo>/pulls/<n>/files" \
  --jq '.[] | select(.filename | test("<regex>")) | .patch'
```

## The whole tree

**Past ~2 questions of the tree, or for any repo-wide sweep, take the whole
tree in one call** — nothing left in the user's repo, unlike a worktree. Then
stop issuing `contents` reads at that SHA; the two paths overlap silently.

```bash
"<skill-dir>/../../scripts/fetch-tree.sh" <owner>/<repo> <head-sha>
```

It prints `result=OK dir=<path> files=<n>`; sweep under that `dir`. **A
`reason=empty` or `reason=fetch` is not an empty answer** — the tree was never
fetched, so a sweep over it establishes nothing, and zero hits is exactly what
an absence criterion is looking for.

## The changed set, derived locally

**Diff against the merge-base** — a base that moved underneath you surfaces
files the PR never touched, and those look exactly like findings:

```bash
git fetch origin <base-branch> pull/<n>/head   # the head SHA won't resolve otherwise
BASE=$(git merge-base origin/<base-branch> <head-sha>)
git diff --name-only "$BASE" <head-sha>        # every round: catches base movement
```

The file list is the part worth re-running every round — cheap, and base
movement is invisible to the delta compare in `references/re-review.md`. Take
hunks from the round's diff section, the delta or the interdiff, not from a
re-derived full diff.

## A tree that has to run

When a review needs to *run* the tree — a type-checker, a build, a probe that
executes something (`references/probes.md`) — make a worktree per
`references/worktree.md`. A probe that only *reads* is not that case: fetch
the files it needs and `awk` over them. Re-running the project's test suite is
not on the list either (`SKILL.md`, step 4). Create a worktree when a specific
need arrives, not speculatively at the start of the review.
