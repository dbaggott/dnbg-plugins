When you send a PR to review from your own session, the session can now start
the reviewer for you. The "Send to review" question offers it: the reviewer runs
in the background, the session answers its rounds, and its reports reach you with
the merge handoff. You can still start the reviewer yourself in a second session.

New option `auto_start_pr_reviewer`, off by default, set with
`/plugin configure dnbg-workflow`: sending a PR to review always starts its
reviewer, without asking who does.

A session whose context is large enough to hand the PR off now gives you one
step instead of two: `/clear`, then one prompt. The fresh session starts the
reviewer.

Review rounds with a reviewer started this way begin sooner, since each side
tells the other when a round is ready instead of waiting for its watch to settle.
