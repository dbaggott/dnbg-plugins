# Setup on opencode

Part of the `setup` skill. On opencode, step 3's report changes in three
places:

- Every `/dnbg-workflow:setup` in it is `@dnbg-workflow:setup`, with the same
  arguments, which is how a skill is run here.
- The **Claude Code** line is the **opencode** line, its fix
  `opencode upgrade` in a terminal.
- There is no **Auto-update** line: `check=auto-update` reads Claude Code's
  settings, and opencode keeps a package added with `#main` up to date itself.
