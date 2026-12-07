`take <PR URL> to merge` now loads a short `shepherd` skill of its own instead of
all of `git-workflow`, and one script does its setup: it takes over the issue's
claim, finds the PR's worktree and prints the first review watch. A fresh session
or subagent taking a ready PR to merge starts for fewer tokens. The prompt is
unchanged, and is now run from a checkout of the PR's repo.

A session that takes over a PR after a push now sees everything posted since the
PR first went to review, rather than only what came after the last commit.
