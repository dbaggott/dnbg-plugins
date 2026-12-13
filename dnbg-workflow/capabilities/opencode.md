## Capabilities on this harness: opencode

The skills name what to do, not the tool that does it. Here:

- **Ask the operator**: the `question` tool, a *picker* of options that always
  adds a typed answer. A dispatched agent, one running in
  a child session through the `subagent` tool, is in *delegated mode* even with
  `question` among its tools: `issue-workflow`'s `references/delegated.md`.
- **Notify the operator**: nothing to do; opencode alerts the operator itself.
- **Start a watch**: a `shell` call with `background: true` and no `timeout`,
  which would stop it. Its exit wakes you; don't read its output before then.
- **Dispatch an agent**: the `subagent` tool, which always runs in the
  background. **Resume an agent**: the `subagent` tool again, with the
  `sessionID` it returned. That id is the agent's id wherever a skill asks for
  one, as in `--agent=<id>`.
- **Hand off to a fresh session**: the operator runs `/new` and pastes the
  prompt you give them.
- **Code-review tool**: none.
- **Skills** are loaded with the `skill` tool, by the ids the skills use, such
  as `dnbg-workflow:git-workflow`.
