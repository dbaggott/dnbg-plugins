Fixed the review-handling reference claiming that the watcher's first round file
carries the PR's full diff. It carries only what was pushed since the watch was
armed, usually nothing; the reference now says so and names `gh pr diff` for an
author that needs the whole diff.
