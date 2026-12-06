# Reviewer: a criterion met by a run

Part of the `reviewer` skill, for a single PR and for an issue's PRs alike. Read
this when an acceptance criterion is met by a run, when the PR description
records a run or says one is pending, and when a run's record lands.

- **A criterion met by a run** (an eval, a live exercise) is met by a recorded
  run, linked from the PR or the issue and carrying its output. Don't re-run it.
  Fetch the run commit, the head and the base branch, and compare the run's
  tree with the tree that will land:

  ```bash
  git diff --name-only <run commit> \
    $(git merge-tree --write-tree origin/<base-branch> <head>)
  ```

  That one list carries the PR's own commits and whatever the base branch
  gained, however the branch was rebased or merged since the run. Recompute it
  at every grading, since the base branch can move with no commit on the PR. A
  head that conflicts with the base branch has no tree to compare yet, and the
  command fails with `fatal: ambiguous argument`: grade the run once the
  conflict is resolved. A run commit that
  can no longer be fetched is a stale record. The run stands while nothing
  under the paths the criterion names as invalidating it differs. Where the
  criterion also names the behavior the run proves, a file listed under the
  paths leaves the run standing when the author's record shows its change does
  not alter that behavior and the file's diff between the two trees bears that
  out; a file the record says nothing about, or one whose effect on the
  behavior you cannot rule out, voids it. Where the criterion names paths
  alone, any change under them voids it. Where it names no paths, judge from
  the list whether anything the run exercises changed. Say
  which changes you judged and on what basis. No recorded run, or a stale one,
  is a blocking finding naming the run, unless the run is one that waits, as
  below.
- **A run your own blocking findings will void**, because a fix you ask for
  lands under its invalidating paths, is not graded this round. Say in the
  round that the run is expected to be stale once the fixes land, and ask for
  it after them.
- **A run that waits** is an observation naming what it waits on, not a
  blocking finding. It is one of:
  - a criterion blocked only on an operator action outside the PR, such as a
    merge in a test repository or a live exercise only the operator can start;
  - a run the PR description records as `pending (deferred until after the
    first clean round)`, per `issue-workflow`'s `references/resolving.md`;
  - a re-run the PR or its orchestrator has recorded as in progress.

  If nothing else blocks, approve, and say in the verdict that the approval is
  conditional on the run. When the run's record lands, re-verdict on it by the
  rule for a criterion met by a run above, recomputing its comparison then.
  With no commit since the head you approved, the record and that comparison
  are the whole re-review; commits since it get the usual delta review as
  well.
