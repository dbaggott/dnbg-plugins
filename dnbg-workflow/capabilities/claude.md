## Capabilities on this harness: Claude Code

The skills name what to do, not the tool that does it. Here:

- **Ask the operator**: `AskUserQuestion`, a *picker* of options that always
  adds "Other". Without it among your tools you are in *delegated mode*:
  `issue-workflow`'s `references/delegated.md`.
- **Notify the operator**: call `PushNotification`, loading it if it is
  deferred; a session without it has nothing to call.
- **Start a watch**: a Bash call with `run_in_background: true` and
  `timeout: 7200000`, without which a headless session stops it after 10
  minutes with no result line. Its exit wakes you.
- **Dispatch an agent**: the Agent tool, `run_in_background: true`.
  **Resume an agent**: `SendMessage` to its id or name.
- **Hand off to a fresh session**: the operator runs `/clear` and pastes the
  prompt you give them.
- **Code-review tool**: `/code-review <path> <range>`, at the effort level the
  operator last chose, never `ultra` (a billed cloud run they start
  themselves), and without `--fix`.
