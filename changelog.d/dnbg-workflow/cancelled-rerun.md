An author no longer counts a CI rerun that never ran to completion as the
test's second failure. `gh run watch --exit-status` exits non-zero for a
cancelled, timed-out or never-started run just as for a failed one;
`git-workflow` now has the author read the run's conclusion first, and rerun
again if the PR's head has not moved.
