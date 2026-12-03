Picking up an issue, or starting or restarting `orchestrate` on one, now reads a
one-line-per-item digest of the issue's thread rather than every comment: the
claim, each decision-log row with its answer, open delegated questions, the
latest review verdicts, and new operator comments, each linking to its comment.
On a long thread this is a few kilobytes where the full thread was close to a
hundred. Collecting a tracking issue's decision rows now filters each thread
down to those rows before reading it.
