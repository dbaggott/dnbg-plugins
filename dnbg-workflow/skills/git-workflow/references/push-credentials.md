# Git workflow: how a worktree pushes

Part of the `git-workflow` skill. Read this when a push from a worktree is
refused. `SKILL.md`'s "Acting as the author" carries the role resolver.

`git-credential-as-role.sh --install` (`SKILL.md`, "Starting a change", step 4)
configures the worktree's own git config with a credential helper that asks the
resolver on every push, and turns an SSH `origin` into an HTTPS push URL so the
helper is asked at all. The main checkout keeps your own credential.

With no author App and an SSH `origin`, pushes then go over HTTPS with `gh`'s
own token, which needs the `workflow` scope to push a change under
`.github/workflows/`: `gh auth status` lists the scopes, and
`gh auth refresh -s workflow` adds it.
