After a merge, the cleanup script now also lists the open issues the merge may
have left out of date: those the PR links or mentions, and those its issues were
blocking. The agent checks each one and fixes what is wrong, without having to
work out which issues to look at.
