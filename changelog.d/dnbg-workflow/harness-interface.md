Claude Code behaves as before. Underneath, everything specific to Claude now
sits behind one interface (the hooks, the tool names, the session id, the
transcript readers), so that other harnesses can be added later.

What you may notice:

- Claiming an issue or writing as a role now checks that dnbg's hooks ran for
  that command. If they did not, because the plugin is disabled or the session
  predates it, the script refuses and says what to do: enable the plugin, or
  start a fresh session.
- Issues are filed through a script that `issue-workflow` names. A bare
  `gh issue create` against a covered repo is blocked even when that skill is
  loaded, and the hook no longer reads your session transcript.
- Hook state, such as the picker-notification marker, now lives under
  `~/.local/state/dnbg-plugins/` rather than Claude Code's plugin data
  directory.
