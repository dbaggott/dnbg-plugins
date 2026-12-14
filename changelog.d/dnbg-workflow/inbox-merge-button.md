A dnbg agent's merge card in dnbg-inbox gets a Merge button. Pressing it merges
the PR the agent's merge command names, choosing the merge the same way as the
command dnbg hands you, and only when that merge would work right now. When the
PR is not ready, such as checks still running where auto-merge is off, nothing
merges and the card says why.

The button merges with the first method the repository allows (squash, then
merge, then rebase). A repository with a merge convention should enforce it in
GitHub's allowed merge methods.
