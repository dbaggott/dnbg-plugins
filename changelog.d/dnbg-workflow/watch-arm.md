**New: a PR watch that was lost is re-armed from GitHub.** When a watch ends
without a line to re-arm from (killed mid-wait, a conflict dealt with, or a PR
taken over from another session), the author and the reviewer now run
`watch-arm.sh`, which prints the watch to start. For an author it also prints
one read of everything posted since the PR went to review, so nothing that
landed while no watch ran is missed. At the merge stage it checks that the head
is approved first.

**Behavior that changes under you:** after pushing a fix, an author no longer
edits the new head into the re-arm line. A running watch follows the author's
own pushes, and every printed line is run as printed.

**A wake reads in one call.** What a watch prints for you to act on now starts
at a `── report ──` line, and a small review round is printed there in full
rather than only named by its file. A build that goes red without naming a
failing test shows the failing job's log up to its error.
