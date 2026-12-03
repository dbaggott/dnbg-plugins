`reviewer`, `orchestrate`, `git-workflow` and `issue-workflow` load less text up
front. Branches most runs never take, such as a resolver refusal, a probe, a
restart or a refused push, now live in reference files that the skill reads when
the run reaches them, so a session carries less context on every request. What
each skill does is unchanged.
