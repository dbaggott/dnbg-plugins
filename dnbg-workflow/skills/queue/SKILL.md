---
name: queue
description: Resolve a list of GitHub issues one at a time, in order, each in an agent session of its own that the operator deals with directly, started by a script that waits for the issue before it to close and spends no tokens. Load when asked to queue issues, run or restart a queue, or work through issues one after another with a session each ("queue <issue URL> <issue URL>", "resolve these in order, one session each", "start the next one when this one merges"). Needs Herdr. Skip for issues that need coordinating, run in parallel, or belong to a tracking issue, which is `orchestrate`, and for one issue, which is `issue-workflow`.
---

# Queue

You start a script and are done: it opens a session on the first issue, waits
for that issue to close, then opens one on the next. No model supervises those
sessions. Each asks its questions and hands over its merge in its own terminal,
and the queue waits at each merge until the operator makes it.

**Offer `orchestrate` instead** when the issues need coordinating: one's design
depends on what another decides, they should run in parallel, or they are a
tracking issue's children.

`<skill-dir>` is the **Base directory** announced when this skill loads.

## 1. Check that it can run

- **Every issue is a full URL on `github.com`, in the current folder's repo.**
  On another host, say the queue is
  GitHub-only, name the host, and stop. Given bare numbers, ask for the URLs.
- **`command -v hc` finds it, and `$HC_TERMINAL_ID` is set.** Otherwise say that
  the queue needs a session in a Herdr terminal, and stop.
- **On Codex, `hc get "$HC_TERMINAL_ID"` shows `codex` running with
  `--no-daemon`.** Otherwise that id can be another session's terminal: ask the
  operator to start Codex again with the flag, and stop.

Read each issue's title and state with `gh issue view <URL> --json
number,title,state,url`. It answers for a pull request too, with a `/pull/`
`url`. One that is not an issue comes out of the list with the operator's
agreement. A closed or claimed issue stays: what an issue's state
means is the script's to decide.

Context the operator gives for an issue goes in that issue's body, per
`issue-workflow`'s "Maintaining issues", before the queue starts. The session
that resolves it sees nothing else.

## 2. Work out the agent command

```bash
hc get "$HC_TERMINAL_ID" | jq -c '{argv: (.foreground.argv // .argv), space: .labels["herdr.space"]}'
```

The agent command is `argv` without any prompt and without the arguments that
resume or continue a session, keeping its model and permission flags. End it
with what introduces a prompt, since the script appends `resolve <issue URL>`:

| Harness | Ends with |
| --- | --- |
| Claude Code, Codex | `--` |
| opencode | `--prompt` |
| Antigravity | `-i` |

## 3. Show it, then start it

Print the issues in order, with closed ones marked as skipped, and the agent
command. Then start the queue without asking, from the repo's main checkout, since
a worktree can be removed while the queue runs:

```bash
hc run --bg --outlive-parent --name queue-<first issue number> \
  --cwd "$(git worktree list --porcelain | sed -n '1s/^worktree //p')" \
  --label herdr.space=<space> -- \
  "<skill-dir>/../../scripts/run-queue.sh" <issue URL>... -- <agent command>
```

Leave `--label` off when `space` is null. Add no `--no-parent` or `--no-notify`:
the script sends its messages to this terminal as its parent, and Herdr reports
the script's exit here.

Read the first lines with `hc read queue-<first issue number>`, then tell the
operator:

- the queue's terminal, and that each session appears as `<repo>-<issue number>`;
- **to keep this session open**, since the queue's messages come here;
- that the same list, given again, restarts the queue.

## 4. When the queue writes to you

- **A message that it is waiting on an issue**: pass it on, with the issue's URL
  and who holds it. The operator either leaves it to whoever is working on it or
  resolves it in a session of their own. The queue is still running.
- **A note that its terminal exited**: read the end of its log with `hc read`.
  `queue done` means every issue is closed. `queue stopped:` says why; report it,
  and once the cause is gone, start the same list again.
