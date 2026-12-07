# Git workflow: after a merge

Part of the `git-workflow` skill. Read this when a PR merges: the merge watch
reports it, or you are told it merged, including in a session that never
handled a review round.

## After a merge

Any time the operator says something about the merge — kicking it off
("merging", "auto-merge is on", "go ahead") **or asserting it is done**
("merged", "it is merged", "done") — **verify state before acting on the
words**. Operators use "merged" for both "the button was clicked, auto-merge is
queued" and "GitHub shows merged"; same phrasing, different states. The cleanup
script reads the state itself, so run it from any checkout of the repo:

```bash
"<skill-dir>/../../scripts/post-merge.sh" <owner>/<repo> <num> [--retrospective]
```

Add `--retrospective` when the session-start note says retrospectives are on
and no sibling PR of yours (`references/multi-repo.md`) is still open.

- **`result=NOT-MERGED state=CLOSED`** — nothing was removed, which leaves the
  worktree in case they reopen; close out as "Then close out" below says.
- **`result=NOT-MERGED state=OPEN auto_merge=scheduled`** — auto-merge is
  scheduled and a running watch will catch it.
- **`result=NOT-MERGED state=OPEN auto_merge=none`** — either they were being
  forward-looking or it has not merged. Say so; don't start a second watch.
- **`result=OK`** — merged, and the cleanup is done: the branch's worktree
  removed, wherever it is, the main checkout switched to the default branch
  and fast-forwarded, the local branch deleted, and the remote one deleted as
  the author when the repo does not delete it on merge. If a watch is still in
  flight it will report `CLOSED state=MERGED` shortly; ignore the duplicate
  rather than cleaning up twice.
- **`result=FAILED failed=<step,…>`** — merged, and the steps it names did not
  finish, each on a `step=<name> result=failed` line above it, with git's own
  error on stderr. Every other step ran. Finish those by hand before starting
  any new work.
- **`result=ERROR`** — nothing ran, the issue sweep below included. Fix what
  `reason=` names and run it again.

The cleanup comes **before any new work**, as does the run on a merge the watch
in `references/merge-wait.md` reports as `CLOSED state=MERGED`.

### Then sweep the issues

On a merge, `OK` or `FAILED`, the script also lists the open issues whose bodies
the merge may have made wrong, one `sweep=<issue URL>` line each, then
`step=sweep`. Read each one's state and body, and skip one that has closed
since, as GitHub may still have been closing a `via=closes` one. Where this
merge made the body wrong, such as still asking for what shipped, fix it per
"Maintaining issues" in `<skill-dir>/../issue-workflow/SKILL.md`, which you read
only then. `sibling=` is for a dispatched author, whose agent definition says
what it changes.

- **`count=0`** with `result=ok`: nothing is owed.
- **`result=incomplete`**: sweep the issues listed, and name each `unread=`
  source in your report, with its reason from stderr.

### Then close out

The merge or the close without one ends your part of the work: close out. With a
reviewer you spawned, its close-out comes first, per
`references/spawned-reviewer.md`, "Its other reports on a PR". Report
per `<skill-dir>/../findings-review/references/report.md`, a delta against the
handoff report `references/merge.md` gave, with Summary opening with the PR's
full URL and the cleanup, or the close. Close out with `role: author`. With
retrospectives on, follow what `post-merge.sh` printed under
`── retrospective ──`, or, when that is missing or lost to compaction, what
`"<skill-dir>/../../scripts/write-retrospective.sh" --begin` prints. With them
off, follow `<skill-dir>/../process-review/references/retrospective.md`,
"When a retrospective is written".
