When a CI rerun of a flaky-looking test is cancelled by a later push, the author
no longer counts it as a second failure. `gh run watch --exit-status` exits
non-zero for a cancelled run just as for a failed one; `git-workflow` now has the
author read the run's conclusion first and treat a failure on the new head as a
new event.
