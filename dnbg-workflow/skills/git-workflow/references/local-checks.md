# Git workflow: running a repo's checks locally

Part of the `git-workflow` skill. Read this as `SKILL.md` step 7 begins, or, as
a shepherd, before your first push.

Find the checks in the repo's `CLAUDE.md` or `CONTRIBUTING.md`, and otherwise in
its CI workflow. The repo's own instructions on what to run win over this file.
When a check's tool is missing, name it in the PR description rather than
install it. Sort the checks by cost:

- **Fast checks**: linters, formatters, type checks, manifest or changelog
  gates, and the tests for what changed. About 30 seconds in total is a guide,
  not a limit.
- **The slower suite**: the rest of the tests that run on this machine.
- **Left to CI**: image builds, smoke tests, end-to-end runs, and anything that
  needs credentials or a platform this machine lacks.

Run any check that prints more than its result with its output sent to a log
file in your draft directory, and read only the result from it, such as the
last lines or the failures: output a command prints enters your context, and a
long build's or suite's fills it.

## Fast checks

Run them once the self-review's fixes are committed, and before every push
after that. The push waits for them, or the "Send to review?" question does when
there is nothing left to push. Fix what they find first. If the slower suite is
still going and shares a port, database or build directory with them, stop it.

A push made before the self-review publishes unfinished work and needs none:
an orchestrated author's push after each commit, or the push for an operator
check. From the commit of the self-review's fixes on, an orchestrated author's
pushes wait for the fast checks too.

A failure the base branch has too, in these or in the slower suite, is not
yours to fix in this PR and holds nothing up: name it under Actionable in your
next report.

## The slower suite

Start it as a background task in the worktree, on the committed work, as the
self-review begins. It runs once per PR, and not at all when the diff touches
nothing it covers. The push, the draft PR, the "Send to review?" question and
`gh pr ready` don't wait for it.

- **It fails**: fix it along with the self-review's findings, or in a later push
  if it finishes after those. When the failure is in a test the diff doesn't
  touch, as `references/watch-results.md` defines that under `result=CHECKS`,
  first rerun that test alone, once. If it passes, carry on, and name the test
  under Actionable in your next report.
- **It passes**: do nothing. CI is still the merge gate, so don't report a local
  pass as CI being green.
- **It ends while a `Delegated question:` of yours is unanswered**: deal with
  the result as above, then end your turn on the same question and its comment
  URL again, so your dispatcher reads the turn as still waiting on it.
- **It is still going when you need to edit the worktree**: stop it, since its
  result would no longer belong to a commit, and don't start it again. The fast
  checks and CI cover the fixes.
- **It is still going at ready**: let it finish if you are keeping the PR. If
  you are handing over to a shepherd, or were dispatched, stop it before your
  ready report: a late failure must not have you pushing to a branch that is
  changing hands.
