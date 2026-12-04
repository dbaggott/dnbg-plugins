# Reviewer: issue mode for a tracking issue

Part of the `reviewer` skill. Read this when `references/issue-mode.md`'s
sub-issue snapshot shows children. It reuses that file's discovery,
`references/issue-wait.md`'s wait, and `SKILL.md`'s per-PR review; the
reads-as-you, writes-as-the-bot rule `issue-mode.md` opens with covers this file
too.

## A tracking issue: whole-project acceptance

A tracking issue's body is a project's design, and its sub-issues carry the work
(`issue-workflow`'s `references/tracking-issue.md`). Each child is reviewed in
its own issue mode. Here you judge whether **the whole was built**, against the
parent's end-to-end acceptance criteria (`A#`), which no child owns and no
per-child review can see. You grade them in one place: the closeout issue, the
child labelled `closeout`, on which the orchestrator closes the project out
(`orchestrate`'s `references/closeout.md`). No PR resolves it, and it is never
unbuilt work.

The orchestrator's comments there open with fixed first lines, posted by the
`login=` of `as-role.sh --login orchestrator <owner>/<repo>`, in either
spelling, `<login>` or `<login>[bot]`; read no other login's as one:

- `**Closeout ready for project review**` hands the issue to you, listing each
  `A#` with the URL of what records it, and the findings table's URL;
- `**Closeout response, round <n>**` answers your round `<n>`, finding by ID;
- `**Closeout run: A<n>**` and `**Closeout findings table**` are the records
  the ready comment links.

1. **List the children** from `issue-mode.md`'s `fetch-issue-set.sh` snapshot: each
   one's `url`, `state` and `labels`, the closeout issue being the one whose
   `labels` hold `closeout`. Re-run it on every return of the watch below,
   `IDLE` included, rather than reusing the last one. A sub-issue added or
   reopened produces no watch event of its own, so the snapshot is the only
   place it shows up.
2. **Hold until every child but the closeout issue is closed.** While any is
   open, wait on the parent, the closeout issue once one is filed, and the open
   children in one call, so a comment or body edit on the parent also reaches you. Read
   `references/issue-wait.md` before the first arm.
   Spawn it in the background with `timeout: 7200000`, as
   `issue-wait.md`'s wait is. Its `--since` follows the first-arm rule in
   `watch-issue.sh`'s header: on the first arm, the `since` `issue-mode.md`'s
   assignment step fixed.

   ```bash
   "<skill-dir>/../../scripts/watch-issue.sh" <owner>/<repo> <parent> [<closeout>] <open child…> \
     --role=reviewer --since=<as above> --slug=<slug> --wake-on=comment,body-edit,close
   ```

   `<slug>` is the bot's login, the `login=` of `as-role.sh --login reviewer
   <owner>/<repo>`, as in `issue-wait.md`'s wait, which keeps your own
   comments from waking it. Linked PRs do not wake it: each child's PRs are
   its own reviewer's, and step 3 reads them. Dispatch
   `ERROR`, `IDLE` and `missing=` the same way, and re-arm from the
   `── re-arm ──` line. `CLOSED` and
   `closed=` split by issue here. When they name only work children or the
   closeout issue, that is progress, not an ending: go back to step 1, and
   re-arm on the parent and whatever of the rest is still open. When they name
   the parent, the assignment ends. Whatever a result's `act=` says, step 1
   comes first on every return. A child whose URL names another repo of the same owner needs its own watch on that repo,
   because the script watches one repo.
3. **Collect the merged PRs.** Run `pr-sources.sh` once per child, taking
   `<owner>/<repo>` and the number from the child's own `url`, and once on the
   parent. Take the union, reading the per-source fields as `issue-mode.md` describes.
   The union is the lines reading `state=MERGED`; read a `state=unknown` one
   with `gh pr view <url> --json state` before leaving it out. An open PR on a
   closed child is not part of it, so name that PR in your verdict.
4. **Find the latest ready comment** on the closeout issue. Grade only when it
   is newer than your last verdict there, or a response comment newer than that
   verdict answers it and names no child added or reopened; a response that
   names one waits for the ready comment posted once that work is built.
   Otherwise wait with step 2's call.
5. **Grade every `A#` against that union and the records the ready comment
   links**, judged on the merged result, not on each PR alone. A criterion's
   `Contributes:` line says which children's PRs to read first, but it does not
   limit what you read. A requirement marked `*(end-to-end: A<n>)*` is graded
   through its `A<n>`. A criterion that needs a run is graded by
   `issue-mode.md`'s rule for a criterion met by a run, its comparison taken
   against the default branch's head in place of a PR's merge tree:
   `git diff --name-only <run commit> origin/<default-branch>`. The findings
   table is not graded: it is the operator's decision, already approved.
6. **Post your verdict as a comment on the closeout issue.** It opens with
   `**Project review, round <n>: ACCEPTED**` or
   `**Project review, round <n>: CHANGES REQUESTED**`, `<n>` counting your
   verdicts there, then gives the merged-PR union by URL and **one line per
   `A#`, every one named**: met, with its evidence (a PR, a file at the merged
   commit, a recorded run), or a finding with the ID `<parent>-B<n>`, or
   `<parent>-O<n>` for a note `SKILL.md`'s "Sort each note" makes Not this PR or
   Author's call, under that label. Every round carries every `A#` line,
   re-graded rather than carried over: this overrides `SKILL.md`'s rule that a
   re-verdict body states only what changed, since these lines are what closes
   the project. Write the body to a file in your draft directory first
   (`<skill-dir>/../git-workflow/references/draft-files.md`), note the time,
   and post it as the bot:

   ```bash
   "<skill-dir>/../../scripts/as-role.sh" reviewer <repo> -- \
     gh api repos/<repo>/issues/<closeout>/comments -F body=@<path> --jq '"\(.user.login) \(.id)"'
   ```

   The printed login must be the bot's, `<slug>[bot]`; if it is not, stop and
   tell the operator.
7. **Keep watching** after each verdict, with step 2's call on the parent and
   the closeout issue, its first `--since` the time step 6 noted. A response comment or a new ready comment starts the
   next round, from step 1; a work child added or reopened sends you back to
   step 2's hold. Report at each verdict, and keep watching after it: the watch
   runs in the background, so a turn you end with it armed is woken when it
   returns. The assignment ends when the parent closes, with the close-out
   `references/issue-mode-wait.md` step 4 gives, with the parent as its
   `issue:`, and the `**Reviewer close-out: assignment ended**` report, last in
   the turn.
