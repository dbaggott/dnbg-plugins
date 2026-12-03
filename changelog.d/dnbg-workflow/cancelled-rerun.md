An author no longer counts a CI rerun that was cancelled or never started as the
test's second failure. `gh run watch --exit-status` exits non-zero for those
just as for a failed run; `git-workflow` now has the author read the run's
conclusion first, and rerun once more if the PR's head has not moved. A
timed-out rerun still counts as a second failure.
