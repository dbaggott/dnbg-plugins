A queue now opens in a Herdr space of its own, named after its first issue, with
its log in the first tab and each session in a tab beside it. Before, sessions
could run without showing up in Herdr at all.

One queue can hold issues from several repos. Each session starts in a checkout of
its own issue's repo, which the agent finds beside the current one or asks you for.

When a queue ends, its tab stays open as your shell. It shows that everything is
done, or the error and the command that goes on from there. The session that
started the queue is still told.
