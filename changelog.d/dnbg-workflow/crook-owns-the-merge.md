The merge command an agent hands you is pinned to the commit that was reviewed
(`--match-head-commit`). If anything is pushed to the PR after the reviewer
approved it, GitHub refuses the merge.

Under Herdr, the merge ask the inbox shows now carries that commit, and
[crook](https://github.com/dbaggott/crook) uses it to make the merge itself.
The inbox's Merge button keeps working after every dnbg-workflow update without
running setup again. Setup no longer records a merge performer for the inbox and
no longer lists "Inbox merges", and `merge-pr.sh` is gone.

Rebuild crook from its current `main` before this update arrives. An older crook
reads the new merge ask as malformed and shows no card for that turn.
