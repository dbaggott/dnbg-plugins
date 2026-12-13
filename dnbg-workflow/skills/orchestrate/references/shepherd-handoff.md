# Orchestrate: handing a ready PR to a shepherd

Part of the `orchestrate` skill. Read this when an author reports its PR ready,
or when there is no live author for a PR out of draft. `<skill-dir>` is the
skill's Base directory.

The author marks its PR ready and ends its turn without arming a watch, with a
report naming the PR, its worktree and its branch (`git-workflow`'s "Handing
off at ready"). Dispatch the reviewer as `SKILL.md`'s "Dispatch the author, then the reviewer" says, then run this with the agent id
the author's dispatch returned, adding `--size=<tokens>` when a `dnbg-workflow`
note at session start names a dispatched handoff size:

```bash
"<skill-dir>/../../scripts/ready-handoff.sh" --agent=<author's id>
```

- **`next=SHEPHERD`**: resume the author, telling it to write its
  retrospective, covering claim to ready, and end, then dispatch the shepherd as
  `dnbg-workflow:author-orchestrated`, with its own draft directory and the
  prompt from `dispatch-prompt.sh shepherd --pr='<PR URL>' --branch='<branch>'
  --worktree='<path>'`, plus `--issue` per issue the PR resolves. Sibling PRs
  (`git-workflow`'s `references/multi-repo.md`) share a claim and a merge order,
  so they get one shepherd: repeat `--pr` and its two flags per sibling, in the
  order the author's report gave.
- **`next=CARRY_ON`**: resume the author, telling it to carry on to its
  watch.
- **`reason=bad-args`**: the id or the size is wrong. Run it again with the id
  the author's dispatch returned, without the transcript's `agent-` prefix.
- **Any other `result=ERROR`**: as `next=SHEPHERD`.

With no live author to measure, as for an out-of-draft PR that step 3 found or
that a dead agent left, dispatch the shepherd at once, one for a set of
siblings. With no author report to give their merge order, the sibling that
carries the closing keyword merges last, which settles a pair; for three or
more, ask the operator for the order of the rest first.

Whichever agent arms the first watch takes its `since` by its own rule, so no
prompt carries one: an author told to carry on by `git-workflow`'s
`references/review-rounds.md`, "Watching for the first review", step 1, and a
shepherd by `shepherd-start.sh`. Each rule's time precedes the pause, so
nothing the reviewer posts meanwhile is lost. From the
shepherd's dispatch on, every event in `SKILL.md` and in this skill's references that
is the author's after ready (its merge handoff, its reminder that the PR is
still open, its final report, its PR closing unmerged, its questions, the
safety net, a resume about the PR's base) is the shepherd's, and its
close-out is collected beside the author's.
