## Capabilities on this harness: Google Antigravity CLI (agy)

The skills name what to do, not the tool that does it. Here:

- **Ask the operator**: `ask_question`, a *picker* of options. Without it
  among your tools you are in *delegated mode*: `issue-workflow`'s
  `references/delegated.md`.
- **Notify the operator**: nothing to do; agy's `notifications` setting alerts
  them when a question or a turn's end needs them.
- **Start a watch**: `run_command` with `WaitMsBeforeAsync: 0`, so the command
  runs in the background. Its exit wakes you.
- **Dispatch an agent**: for a dnbg agent type such as `author-orchestrated`,
  first define it once per session with `define_subagent`: name
  `<type>-agy`, the `description` from `<skill-dir>/../../agents/<type>.md`'s
  frontmatter, that file's body after the frontmatter as `system_prompt`, and
  `enable_write_tools: true`. Then `invoke_subagent` it with the prompt.
  **Resume an agent**: `send_message` to its conversation id.
- **Hand off to a fresh session**: the operator runs `/new` and pastes the
  prompt you give them.
- **Code-review tool**: `/review-agent` with the range to review, read-only,
  its report returned to you.
