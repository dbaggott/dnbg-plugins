---
name: shepherd
description: Take a PR that is already out of draft from ready to merge, in a fresh context that did not implement it — claim its issue, watch for reviews, answer them, hand over the merge, clean up after it. Load when asked to "take <PR URL> to merge", with or without "and start its reviewer", for one PR or several siblings. Load this alone, not `git-workflow`, which it loads itself if code has to change. Skip for a PR your own session implemented, which stays with `git-workflow`, and for reviewing a PR, which is `reviewer`.
---

# Shepherd

You take a PR from ready to merge, after the agent that implemented it handed it
off. Never merge it yourself: only a human merges PRs.

You know the PR only from GitHub and git. Never read the implementer's
transcript. Read each file below only at the step that names it. Don't load
`git-workflow` before step 3, or `issue-workflow` for the claim, which step 1
settles.

`<skill-dir>` is the **Base directory** announced when this skill loads. Every
`references/<file>.md` below, and every one named inside such a file, is
`<skill-dir>/../git-workflow/references/<file>.md`. Where one cites
`SKILL.md`'s "Acting as the author", use the next section.

This flow is GitHub-only. If the PR URL's host is not `github.com`, say so, name
the host, and stop.

## Writing as the author

Every write on the forge goes up as the author role, with any body drafted in
your draft directory (`references/draft-files.md`):

```bash
"<skill-dir>/../../scripts/as-role.sh" author <owner>/<repo> -- gh …
```

Reads run under your own auth. At `as-role.sh: result=ERROR`, nothing ran: fix
what it names, and never make the write another way.

## 1. Start

Run this from a checkout of the PR's repo, any worktree included:

```bash
"<skill-dir>/../../scripts/shepherd-start.sh" --pr=<PR URL> --round-dir=<draft directory> \
  [--issue=<issue URL>] [--stamp=<version>] [--label=<label>]
```

Pass one `--issue` per issue your prompt names; without one, the script takes
the issues the PR closes. `--stamp` is the version in the session-start note
`## dnbg-workflow <version>`, and `--label` the claim label, when a note there
names one.

- **`result=OK`**: the claim is yours and the first watch call is under
  `── arm ──`. At `claim=none`, when the PR's description says it resolves an
  issue, as a multi-repo sibling's does without closing it, run this again with
  that `--issue`. With no issue at all, a dispatched shepherd posts its
  delegated questions on the PR.
- **`result=STOP claim=<line>`**: the issue's claim is not yours to take over.
  Settle that line per `<skill-dir>/../issue-workflow/references/claiming.md`,
  as for any pickup, through its "Claim it", then run this again.
- **`result=ERROR`**: `not-a-checkout` and `wrong-repo` are where you ran it.
  `draft` means the PR is not out for review: ask the operator whether to send
  it (without `AskUserQuestion`:
  `<skill-dir>/../issue-workflow/references/delegated.md`), mark it with
  `"<skill-dir>/../../scripts/mark-ready.sh" <owner>/<repo> <n> --round-dir=<draft directory>`
  if so, and run this again. For any other, fix what `reason=` and stderr name
  and run it again.

**Spawn the `── arm ──` line as printed** as a **background** task (Bash
`run_in_background: true`, `timeout: 7200000`), and each `── re-arm ──` line a
watch prints the same way. Never compose one by hand. Read
`references/watch-results.md` on the watch's first return. Since it reports
everything posted since review began, check whether a thread is already answered
before you answer it.

**Your prompt alone decides whether you start a reviewer now**, never
`auto_start_pr_reviewer`. The operator can still ask you for one later.

- **With "and start its reviewer"**, first look for a reviewer of that PR still
  running in your session, where the harness lists agents, and stop it: one
  that outlived `/clear` would post beside yours. Then follow
  `references/review-rounds.md` step 3 with `--starts=agent`, whose
  `references/spawned-reviewer.md` you then follow as the author does.
- **Without it, or when you were dispatched**, start none: the operator has the
  reviewer's prompt, or the orchestrator dispatched the reviewer.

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

Load the `git-workflow` skill, whose steps 4 to 6 and 9 and "Writing the PR
description" cover the change. Then work in the worktree that step 1's
`worktree=` named. At `none`, add one on the PR's branch (`gh pr view <n> --repo
<owner>/<repo> --json headRefName,headRefOid`) rather than a new branch, after
`git fetch origin` and `git worktree prune`, and run `git-workflow` step 4's
credential `--install` on it:

```bash
git worktree add .worktrees/<branch> <branch>
```

When git refuses because the main checkout has the branch, leave that checkout
alone and ask, as below.

Read `git status` there first. When its `HEAD` is not the PR's `headRefOid`,
bring it there with `git merge --ff-only origin/<branch>`; when that refuses,
the branch holds commits the PR lacks, which are not yours to drop, so ask the
operator, or post a `Delegated question:` when you were dispatched.

Before every push you make, a stacked PR's rebase included, run the fast checks
per `references/local-checks.md`. Start no background suite.

## 4. After the merge

`references/post-merge.md`. Your close-out's retrospective covers ready to
merge only, with `role: author`.

A stacked PR whose base merged or moved is rebased per
`references/stacked-branch.md`, "A stacked PR whose base moved", which
`references/merge-wait.md` sends you to.

## Taking sibling PRs to merge

A change that spans repos is a set of sibling PRs (`references/multi-repo.md`),
and its implementer hands you the whole set: several `take <PR URL> to merge`
lines, or a dispatch naming several PRs. They come in merge order, a PR that
another sibling depends on before it. Take every PR through steps 1 to 4, with
these differences:

- **One start per PR**, each from its own repo's checkout, all with your one
  draft directory. The siblings resolve one issue, so the first run that names
  it claims it and the rest find it yours.
- **One auto-handle choice for the set.** An operator who picks "Auto-handle
  all rounds" (`references/review-findings.md`) for one sibling has picked it
  for all of them.
- **One merge handoff, once every sibling is clean.** A sibling that comes back
  clean before the others gets its merge watch and waits for them. Compose the
  handoff (`references/merge.md`) only when the last one is clean, with one
  `merge-command.sh` run over the set then. It names every sibling, with its
  command, in the order you were given, and says to merge them in that order. A
  sibling that merges before the handoff, or out of that order, goes in your
  next report, and the others carry on.
- **One close-out, after the last sibling.** Run `post-merge.sh` on each PR
  as it merges or closes, but close out (`references/post-merge.md`, "Then
  close out") only once none is open, covering the whole set.
