# Reviewer: issue mode, the discovery loop

Part of the `reviewer` skill. Read this straight after `references/issue-mode.md`'s
first discovery pass, on every issue-scoped assignment, and act on that copy at
later returns. Read it again when the context has been compacted since you read
it. The reads-as-you,
writes-as-the-bot rule that file opens with covers this file too.
⚠️ **Discovery is continuous, not one-shot — the set is never frozen.** `issue-mode.md`'s
whole-set rule guards the *spatial* miss (reviewing one PR of a pair). The
*temporal* miss is the likelier one and needs its own guard: siblings are paired
by branch name rather than by when they open (see
`<skill-dir>/../git-workflow/references/multi-repo.md`), so an infra PR and its
app sibling routinely go up hours or days
apart. Discover once and the failure is
worse than missing a PR: the first one merges, you clean up and report the review
complete, and the PR that joins the issue the next day is never looked at. That
is reporting success over half a change.

So the assignment is a loop, not a pass:

1. **Discover** — re-run `pr-sources.sh` as `issue-mode.md` does.
2. **Review and watch** every open PR found that you haven't already reviewed.
3. **On every watcher return but a PR watch's `IDLE`, discover again** before
   deciding anything. A PR that appeared while you were watching another joins the
   set here. **Skip it while an issue-level wait is armed** — that wait finds
   everything a discovery pass would, and sooner (see `references/issue-wait.md`'s source-3 note), so
   a PR watcher's return need only handle its own PR. Discover with no issue wait
   armed, at any `CLOSED`, and on the issue wait's own `ACTIVITY`.
4. **End only when a fresh discovery pass finds no open PR *and* the issue is
   closed.** An open issue with everything merged means more work may still be
   coming; that is not completion. A dispatcher's message that the issue stays
   open also ends it: stop your issue wait by its task id first. That end is
   your close-out, with the issue as its `issue:`. With retrospectives on, run
   `"<skill-dir>/../../scripts/write-retrospective.sh" --begin` and follow what
   it prints. With them off, follow
   `<skill-dir>/../process-review/references/retrospective.md`, "When a
   retrospective is written". Its report is
   one per `<skill-dir>/../findings-review/references/report.md` on the
   assignment, its Summary naming the issue and each PR you reviewed with how
   it ended, and its first line is exactly
   `**Reviewer close-out: assignment ended**`. When the end comes in the same
   turn as the last PR's close-out, both reports go in that turn, laid out per
   `references/watch.md`'s "Report the review", with this one last.

`gh search prs --owner <owner> head:<branch>` doesn't rescue a one-shot pass
either — it is equally discovery-time, and it only finds siblings sharing a
branch name, so a later follow-up PR on its own branch is invisible to it.

Arm the issue wait only when a discovery pass leaves no PR to review, or holds
one back as a draft; read `references/issue-wait.md` before arming it, for the
first-arm rule its `since` follows and the re-arm line every later arm uses.

Per PR, run `SKILL.md`: mint a token, review, post, and watch.
