dnbg now runs on opencode 2.5.1 or newer. `opencode plugin add
'github:dbaggott/dnbg-plugins#main'` installs `dnbg-workflow`, `dnbg-practices`,
`dnbg-work-summary` and `dnbg-agent-summaries` as one package. On opencode you
get the always-on rules, the worktree and issue-filing gates, the orchestrate
agents, background watches and the context-size handoff. The README's harness
table and `docs/requirements.md` list it.

Claude Code users see no change. `context-size.sh --agent=<id>` now also
accepts `_`, for opencode's session ids.
