Claude Code users see the same notices and hand-off lines as before. Underneath,
the `/clear` hand-off, `/dnbg-workflow:setup`, the `claude update` notice and
the sandbox hint that dnbg's hooks and scripts print, and the minimum client
version check, now come from each harness's own entries, so that other
harnesses can supply their own.

The `setup` skill's version check is now called `client` rather than
`claude-code`, and the skill relays the update instruction the check prints.
