The inbox writer now labels only the Herdr terminal whose agent ran the hook. It no longer reads `HC_TERMINAL_ID`, which a process shared between sessions passes on from whichever terminal started it.

On Codex, start sessions with `codex --no-daemon` to get inbox cards. A default Codex session runs its hooks in Codex's shared background daemon, so it now writes nothing. Before this change it could put its turn on another agent's terminal.
