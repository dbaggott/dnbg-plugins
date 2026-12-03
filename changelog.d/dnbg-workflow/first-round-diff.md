Fixed `git-workflow` telling the author that the first review round already
included the PR's whole diff. It includes only changes since the review watch
started, usually none, so an author resumed without the code in context could
believe it had read a diff it never saw. It now says to fetch the diff with
`gh pr diff` when needed.
