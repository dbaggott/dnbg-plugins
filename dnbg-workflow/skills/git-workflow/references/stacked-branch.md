# Git workflow: a stacked PR

Part of the `git-workflow` skill. Read this when your prompt names a branch to
stack on, before step 4's calls, including on a worktree or PR you continue;
when `merge-command.sh` prints `form=stack` (`references/merge.md`); and when
your stacked PR's base merged or moved, or you were told a PR was stacked on yours (`references/merge-wait.md`). It changes `SKILL.md`'s steps 4, 7, 8 and 9,
the merge command and the merge wait where it says, and nothing else.

## Step 4: the base

When your prompt names a branch to stack on, that branch is the base: `origin/<that branch>` stands in for `origin/<default-branch>` in step 4's `git worktree add` and in step 7's ranges. Note `git rev-parse origin/<that branch>` now, as the recorded base head step 8 writes down.

## Step 8: the PR

Add `--base <that branch>` to `gh pr create`, and keep the line `Stacked on <branch> of <PR URL>, recorded base head <sha>.` in the as-built section of each rewrite of the description while the PR stays stacked.

Then put the PR in its base PR's GitHub stack, as the author, with the base PR your prompt's stack line named. In a stack, GitHub rebases the PR itself when its base merges, and one merge lands it with the PRs below it ("Merging a PR in a stack" below):

```bash
"<skill-dir>/../../scripts/as-role.sh" author <owner>/<repo> -- \
  "<skill-dir>/../../scripts/stack-prs.sh" <owner>/<repo> <number> --onto=<base PR number>
```

`result=OK stack=<n>` adds the line `GitHub stack <n>.` under the stacked one, kept in every rewrite of the description for as long as the PR is open: a PR stays in its stack after its base merges, and the stack decides its merge command. Any `result=ERROR` adds nothing, and the PR takes the rebase in "A stacked PR whose base moved" below when its base merges. `not-top`, `not-default-base` and `unsupported-forge` are by design: another PR already sits on the base, the base PR's own chain was never stacked, or the forge has no stacks. The rest name a call that failed: say so when you announce the PR, so the operator can have it retried.

## Merging a PR in a stack

GitHub refuses `gh pr merge` on a PR in a stack, so `merge-command.sh` prints its asynchronous merge, which lands the PR together with every open PR below it. With the command, tell the operator:

- **At `ready=after-checks`**, which required checks are outstanding, from the `check=` lines of the PRs in the stack, and that the command works once they pass. With no `check=` line, they have not reported yet.
- **At `ready=now`**, each `check=` line, as for `plain` in `references/merge.md`.
- **What the block prints.** `merged <sha>`; `failed <message>`; `enqueued`, when a merge queue took the stack and your watch reports the landing; or `pending` after two minutes, when the second line is run again. Without one of those it prints GitHub's answer to the request: a 200 means the PR was already merged or queued, a 409 that an earlier request is still running and nothing new was asked.
- **That a `failed` has to come back to you.** Your merge watch cannot see it. It is a merge that did not happen, which you surface and ask about. The PRs below the failed one may have landed; the failed one and those above it stay open.
- **That a merge run from a PR below instead** lands only that PR and the ones under it, leaving this PR open for GitHub to rebase, with a fresh handoff after its re-verdict.

## A stacked PR whose base moved

The one exception to `references/merge-wait.md`'s surface-and-ask on
`result=DIRTY` is a stacked PR, whose description records a base head
("Step 8: the PR" above), when its base PR merged or was rebased. A
squash or a rebase rewrites the base's commits, so the PR still carries the old
ones: on `result=DIRTY`, or when told the base PR merged, rebase it past them.
Its merge may not conflict, so the message is the trigger as often as the watch.

When the description records `GitHub stack <n>`, GitHub rebases the PR itself,
and the forge head is what moves: your worktree's `HEAD` still carries the old
commits. So first `git -C <worktree-path> fetch origin` and compare
`git -C <worktree-path> rev-parse origin/<branch-name>` with `HEAD`. You are the
branch's only pusher, so a different SHA means GitHub moved it, whatever the
repo's merge method: `git -C <worktree-path> reset --hard origin/<branch-name>`,
then steps 1 and 4 below only, and arm the review watch as the closing paragraph
says; you rebase nothing. The same SHA means the cascade has not reached the PR,
or did not run: re-read every 20 seconds for up to two minutes, then go on to
step 1 below as for a PR in no stack. A `DIRTY` on a head GitHub already rebased is
the ordinary case: surface and ask.

1. `git -C <worktree-path> fetch origin`, then read the base:
   `gh pr view <num> --repo <owner>/<repo> --json baseRefName`. If the base
   PR merged and this PR still targets its branch, which happens when that
   branch was not deleted, retarget it as the author:
   `gh pr edit <num> --repo <owner>/<repo> --base <default-branch>`.
   `<base>` below is the base after any retarget.
2. Test whether `origin/<base>` still carries the commits this branch was cut
   from: `git -C <worktree-path> merge-base --is-ancestor <recorded base head>
   origin/<base>`.
   - **It does not**, and the same test against `HEAD` holds: the base was
     squashed or rewritten. Go on to step 3.
   - **It does**, as after a merge commit, and the watch reported no
     `result=DIRTY`: nothing needs rebasing. Do step 4
     and skip the rest. If `pr-verdict.sh` still reads HEAD approved, go on to
     `references/merge.md`'s handoff. If not, since a retarget can dismiss an
     approval with HEAD unmoved, comment on the PR asking the reviewer to
     re-verdict the unchanged head, and arm the review watch.
   - Anything else is the ordinary case above: surface and ask.
3. Rebase, run the fast checks (`references/local-checks.md`), then push:

   ```bash
   git -C <worktree-path> rebase --onto origin/<base> <recorded base head>
   ```

   ```bash
   git -C <worktree-path> push --force-with-lease
   ```

   A rebase that stops on a conflict is the ordinary case: `git rebase
   --abort`, then surface and ask.
4. In the description, drop the stacked line when the base is now the default
   branch, or record `origin/<base>`'s SHA as the new base head when it is
   not. A `GitHub stack <n>` line stays either way.

When told instead that a PR was stacked on yours, and your handoff carried
`gh pr merge`, that command is refused from now on: compose the handoff again
per `references/merge.md`, adding the `GitHub stack <n>.` line to your
description, and send it; the merge watch runs on. A handoff that already carried the stack's command stands as it is.

The head moved, so the review is no longer clean: arm the review watch, per
`references/review-rounds.md`, not the merge watch. The reviewer re-verdicts on
the new head, which reaches you as `ACTIVITY`, and `references/merge.md`'s
handoff follows as after any clean review, composed from the copy you read for
the first one.
