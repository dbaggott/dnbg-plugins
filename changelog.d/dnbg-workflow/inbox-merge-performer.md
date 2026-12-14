In `dnbg-inbox`, a merge card about a GitHub PR now offers Merge whichever agent
asked, and shows the merge command dnbg composes from GitHub when the inbox
lists it, or why there is nothing to merge yet, in place of the command the
agent wrote at the end of its turn. dnbg-workflow's setup now records where its
merge scripts are, so the inbox finds them on every harness: run the setup once
on Codex, OpenCode or Antigravity CLI to give their inbox Merge. Update
`dnbg-inbox` to a build from this release.
