# Git workflow: taking a ready PR to merge

Part of the `git-workflow` skill. Read this when you are the **shepherd**: a
fresh context that takes a PR already out of draft from ready to merge, after
the agent that implemented it handed it off at `SKILL.md` step 11. You were
started with `take <PR URL> to merge`, which may add `and start its reviewer`,
or dispatched with a prompt that says so. This file is your whole job. `SKILL.md` carries "Acting as the author",
which every write below goes through, and the repo's merge settings.

You know the PR only from GitHub and git. Never read the implementer's
transcript. Read each thing below only when the step that names it needs it.

## Taking sibling PRs to merge

A change that spans repos is a set of sibling PRs (`references/multi-repo.md`),
and its implementer hands you the whole set: several `take <PR URL> to merge`
lines, each with or without `and start its reviewer`, or a dispatch naming several PRs. They come in merge order, a PR that
another sibling depends on before it. Take every PR through steps 0 to 4, with
these differences:

- **Claim once.** The siblings resolve one issue, so step 0 claims it for the
  first PR and finds it already yours for the rest. `claim-issue.sh` takes the
  owner and repo from the issue's URL, which may not be the PR's repo.
- **One watch per PR**, each with your one draft directory as its
  `--round-dir`. `watch-pr.sh` names each round file after its PR and head and
  makes it unique with `mktemp`, so the watches never write over each other.
- **One auto-handle choice for the set.** An operator who picks "Auto-handle
  all rounds" (`references/review-findings.md`) for one sibling has picked it
  for all of them.
- **One merge handoff, once every sibling is clean.** A sibling that comes back
  clean before the others gets its merge watch and waits for them. Compose the
  handoff (`references/merge.md`) only when the last one is clean, reading each
  sibling's state then. It names every sibling, with its command, in the order
  you were given, and says to merge them in that order. A sibling that merges
  before the handoff, or out of that order, goes in your next report, and the
  others carry on.
- **One close-out, after the last sibling.** Run `post-merge.sh` on each PR
  as it merges or closes, but close out (`references/post-merge.md`, "Then
  close out") only once none is open, covering the whole set.

## 0. Claim the issue, when the PR resolves one

```bash
gh pr view <n> --repo <owner>/<repo> --json closingIssuesReferences,body,headRefName,headRefOid
```

The issue is the one `closingIssuesReferences` names, or, on a multi-repo
sibling that does not close it (`references/multi-repo.md`), the one the
description says it resolves. Read its claim:

```bash
"<skill-dir>/../../scripts/claim-issue.sh" <owner>/<repo> <issue> --as=author
```

- **`OWN`**: a dispatched shepherd shares its orchestrator's session id.
  Proceed.
- **`FOREIGN` reading `handed_over=1`**: the implementer handed it to you
  across `/clear`. Claim it with `--claim`, per
  `<skill-dir>/../issue-workflow/references/claiming.md`, "Claim it", without
  asking, and without the project check or `pr-sources.sh`: the open PR it
  would list is the one you are taking.
- **Anything else**: `claiming.md`'s cases, as for any pickup.

With no issue, claim nothing. You orient from the PR alone, and a dispatched
shepherd posts its delegated questions on the PR
(`<skill-dir>/../issue-workflow/references/delegated.md`).

## 1. Arm the first watch

Follow `references/review-rounds.md`, "Watching for the first review", steps 1
and 2, on a PR that is already out of draft: `since` is its last commit's
`committedDate`, so a review posted before you arrived still wakes the watch.
Read `references/watch-results.md` on the watch's
first return, as that file says.

**Your prompt alone decides whether you start a reviewer now**, never
`auto_start_pr_reviewer`. The operator can still ask you for one later.

- **With "and start its reviewer"**, first look for a reviewer of that PR still
  running in your session, where the harness lists agents, and stop it: one
  that outlived `/clear` would post beside yours. Then follow
  `references/review-rounds.md` step 3 with `--starts=agent`, whose
  `references/spawned-reviewer.md` you then follow as the author does.
- **Without it, or when you were dispatched**, skip that step 3: the operator
  has the reviewer's prompt, or the orchestrator dispatched the reviewer.

## 2. A round arrives: read its verdict before its diff

The round file's `── diff ──` section is a delta since the head the watch was
armed on, so on the first round it is empty. Read from `── activity ──` on, and
take every diff below from `gh pr diff <n> --repo <owner>/<repo>` or from git
in the worktree, never from the round file. Take the first case that fits:

- **A clean approval**, including a labelled one (`references/review-received.md`):
  follow its clean-review path through `references/merge.md` and
  `references/merge-wait.md`. Read nothing else about the PR: the reviewer has
  read the code. An **Author's call** item was written for the implementer, so
  check it against what you can see: your own session, which runs on the same
  machine, plugin and harness; the PR description; the issue digest
  (`<skill-dir>/../../scripts/issue-digest.sh <owner>/<repo> <issue>`); and the
  diff of the files the item names. Fix one that is real (step 3 first), and
  drop one that is not. One that turns on the implementer's intent, which
  neither the description nor the issue records, goes to the operator, or
  as a `Delegated question:` when you were dispatched. Put each item under
  Observations in the handoff with what you did about it: fixed, dropped and
  why, or escalated and the answer.
- **Changes requested, or a comment with findings**: read the PR description,
  the issue digest when there is an issue, and the whole diff. Then go to
  `references/review-findings.md`.
- **An approval with notes that are not labelled**, as from a human: read the
  PR description, the digest, and the diff of only the files the notes name.
  Then go to `references/review-findings.md`, whose picker carries the
  decision.

Any other result is `references/watch-results.md`'s, and reads only what that
result names.

## 3. Before changing code

Find the PR's branch in `git worktree list` in the local clone. When none has
it, add one on that branch rather than a new one, after `git fetch origin`:

```bash
git worktree add .worktrees/<branch> <branch>
```

Either way, run `SKILL.md` step 4's credential `--install` on it, and read
`git status` there first. When its `HEAD` is not the PR's `headRefOid`, bring
it there with `git merge --ff-only origin/<branch>`; when that refuses, the
branch holds commits the PR lacks, which are not yours to drop, so ask the
operator, or post a `Delegated question:` when you were dispatched.

Before every push you make, a stacked PR's rebase included, run the fast checks
per `references/local-checks.md`. Start no background suite.

## 4. After the merge

`references/post-merge.md`. Your close-out's retrospective covers ready to
merge only, with `role: author`.

A stacked PR whose base merged or moved is rebased per
`references/stacked-branch.md`, "A stacked PR whose base moved", which
`references/merge-wait.md` sends you to.
