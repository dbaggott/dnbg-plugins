## Capabilities on this harness: OpenAI Codex CLI

The skills name what to do, not the tool that does it. Here:

- **Ask the operator**: `request_user_input_async`, which returns at once.
  Codex shows the question and its options to the operator as a plain list,
  and the answer comes back as the operator's next message, so end your turn
  after asking and act on that message. Where only `request_user_input` is
  offered, it waits for the answer instead. Only the
  root thread can ask: a dispatched agent, one `spawn_agent` started, is in
  *delegated mode*: `issue-workflow`'s `references/delegated.md`.
- **Notify the operator**: nothing to do; Codex alerts the operator on
  approvals and at a turn's end.
- **Start a watch**: never run a watch command yourself: no command wakes you
  when it exits, so you would be polling it. Start it with `spawn_agent`, with `fork_turns: "none"` and a `message` telling the agent
  to run the watch command, to poll it with an empty `write_stdin` and
  `yield_time_ms: 300000` until it exits, and to reply with its last line of
  output. Then `wait_agent` with `timeout_ms: 3600000`, again each time it
  times out, until the agent's reply arrives; that reply is the watch's
  result.
- **Dispatch an agent**: for a dnbg agent type such as `author-orchestrated`,
  `spawn_agent` with `fork_turns: "none"`, a `task_name` of your own, and as
  `message` the body of `<skill-dir>/../../agents/<type>.md` after its
  frontmatter, then the prompt. It returns a task path, `/root/<task_name>`,
  which is the agent's id wherever a skill asks for one, as in
  `--agent=<id>`. **Resume an agent**: `followup_task` to that task path. To
  learn that one finished, `wait_agent`.
- **Hand off to a fresh session**: the operator runs `/new` and pastes the
  prompt you give them.
- **Code-review tool**: `codex review --base <base-branch>`, run in the
  worktree as a shell call, its findings read from its output.
- **Sandbox**: dnbg runs only with `--sandbox danger-full-access`. Inside
  Codex's sandbox a command cannot write `.git`, reach GitHub or keep dnbg's
  state, and dnbg's scripts stop and say so.
