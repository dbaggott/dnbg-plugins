# Git workflow: the merge handoff

Part of the `git-workflow` skill. Read this the first time in the session a
review is clean and you are composing the merge handoff, and compose a later
handoff, such as one after a re-verdict, from that copy and a fresh run of the
script. Read it again when the watch result that brought you here is `ERROR`,
when a watch returned no `result=` line, or when the context has been compacted
since you read it. `references/review-received.md` routes here.
`references/merge-wait.md` carries the watch until the merge lands, and
`references/post-merge.md` the cleanup after it.

## The merge command

Run this each time you hand the operator a merge command, with one `--pr` per
open sibling PR, in merge order:

```bash
"<skill-dir>/../../scripts/merge-command.sh" --pr=<PR URL>
```

Add `--method=squash|merge|rebase` when the repo documents a merge convention.
Put the lines under `── command ──` in the handoff exactly as printed, in a
fenced block of their own. Never compose or change a command by hand. What to
say with it depends on the `form=` on each `pr=` line:

- **`plain`**: works now. With `check=` lines under it, name each check and its
  state, and say that nothing on the repo holds the merge for them. When one is
  `failure` or `cancelled`, don't call the PR ready to merge. When all are
  `pending`, whether to let them finish is the operator's call. Hand the command
  over either way.
- **`auto`**: works now, and GitHub merges once the required checks pass. Name
  each `failure` or `cancelled` check, which stops the merge if it is required.
- **`after-checks`**: say that required checks are outstanding, and that the
  command and the browser's merge button work once they pass. Name each
  `failure` or `cancelled` check, as for `auto`.
- **`stack`**: say what `references/stacked-branch.md`, "Merging a PR in a
  stack", lists.
- **`none`**: there is no command for that PR. When `decided_by=` names a PR
  below it, or the reason is `waits-on-base`, the handoff still goes out, with
  its report and no command: say which PR the merge waits on, and why.
  Otherwise send no merge handoff. Then, by `reason=`:
  - `not-approved`: run `pr-verdict.sh` on that PR, per
    `references/approval.md`. At `verdict=APPROVED at_head=1
    reviewed_after_head=1`, the repo requires another approval, which
    `review_decision=` names: surface it and ask. Otherwise the reviewer
    re-verdicts unprompted, so wait for it.
  - `reviewed-after-head-unknown`: GitHub cannot date the approval against the
    head, so ask the operator whether to go ahead. Once they say to, run the
    script again with `--accept-unknown-review`. Never pass it without their
    answer.
  - `waits-on-base`: the command comes in the fresh handoff after the rebase
    (`references/stacked-branch.md`, "A stacked PR whose base moved"). When the
    base is a branch no PR merges, such as a release branch, say so and ask
    instead.
  - `behind`: say the branch needs an "Update branch" click. Under a merge
    queue it often clears unaided.
  - `indeterminate`: GitHub is still working out whether the PR can merge. Run
    the script again in a minute, and report it if the answer is the same.
  - `unrecognised`: GitHub returned a merge status the scripts don't know. Say
    what came back, which is `.merge.cause` in the first line
    `"<skill-dir>/../../scripts/fetch-pr-state.sh" <owner>/<repo> <num>`
    prints, and don't guess what it means.
  - `dirty` (a conflict), `checks_failing`, `review_required` or `terminal`:
    surface it and ask. For `terminal`, read the cause first, per
    `references/merge-wait.md`, "On `result=BLOCKED cause=terminal`".

On `result=ERROR`, carry no command and say which read failed: `repo-query`
(the repo's merge settings, which GitHub shows only to an account with push
access), `pr-state`, `pr-verdict` or `stack-read`. Fix the call on `bad-args`.

## The report that goes with the command

Below the command, report the cycle per
`<skill-dir>/../findings-review/references/report.md`. The operator reads it
before deciding to merge, so an item here can still send the PR back for one
more change, where the same item read after the merge costs a second PR.

- **Summary**: the PR, what it ships as-built, and how the cycle went (rounds,
  verdicts, anything the review changed about the work).
- **Observations**: something surprising in the code you touched, an
  assumption the change now rests on, a check that passed for a reason worth
  knowing, a finding you declined because the operator told you to, naming
  where they said so, and each Author's call item with whether you fixed it.
- **Actionable**: each item the reviewer labelled Not this PR, findings
  deferred with "Merge as-is", a finding you declined in a reply on your own
  judgement, setup or config the merged change will need, an out-of-scope
  defect you left alone.

Write each item's findings entry now, at this handoff, per
`<skill-dir>/../findings-review/references/entry.md`, and name its path on the
item's line. Look first for an entry already on the PR, such as the reviewer's
for a Not this PR item, and name it instead, as that file's "Who writes an
entry" says; a finding you declined that the reviewer still holds gets your own
either way. The operator-ordered decline gets none. Process friction that did
not stop the task, such as a skill step that did not fit, goes under none of
these headings, Actionable included, and is not offered for filing here: it
waits for your close-out, per `report.md`'s "At a close-out".

This report is the handoff the post-merge report in `references/post-merge.md`
is a delta against.
