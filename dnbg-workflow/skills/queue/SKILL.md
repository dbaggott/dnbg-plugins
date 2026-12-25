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

- **Every issue is a full URL on `github.com`.** On another host, say the queue
  is GitHub-only, name the host, and stop. Given bare numbers, ask for the URLs.
- **Each issue's repo has a checkout on this machine**, where its session will
  start. Look at the current folder's repo, then at the folders beside it, by
  their `origin`. Ask the operator for any you don't find. Take the main
  checkout, the first line of `git -C <folder> worktree list`, since a worktree
  can be removed while the queue runs.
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
hc get "$HC_TERMINAL_ID" | jq -c '.foreground.argv // .argv'
```

The agent command is that without any prompt and without the arguments that
resume or continue a session, keeping its model and permission flags. End it
with what introduces a prompt, since the script appends `resolve <issue URL>`:

| Harness | Ends with |
| --- | --- |
| Claude Code, Codex | `--` |
| opencode | `--prompt` |
| Antigravity | `-i` |

## 3. Show it, then start it

Print the issues in order, with closed ones marked as skipped, each repo's
checkout, and the agent command. Then start the queue without asking, in a Herdr
space of its own. Herdr names the space after the folder its first tab is in, so
make one with the name to show: `queue <repo>-<number>` for the first issue, and
` +<how many more>` when there are more.

```bash
folder="${XDG_STATE_HOME:-$HOME/.local/state}/dnbg-plugins/queues/<name>"
mkdir -p "$folder"
hc run --json --bg --outlive-parent --cwd "$folder" \
  --label "herdr.space=queue-$(date +%s)" -- \
  "<skill-dir>/../../scripts/run-queue-tab.sh" \
  --in <checkout> <issue URL>... [--in <checkout> <issue URL>...]... \
  -- <agent command>
```

Keep the operator's order: a repo's `--in` can come more than once. Add no
`--name`, since the tab stays open after the queue ends and would keep a restart
from taking the name, and no `--no-parent` or `--no-notify`: the queue's messages
go to this terminal as its parent.

Read the first lines with `hc read <address>`, the `address` that `hc run`
printed, then tell the operator:

- the space's name, that the queue's log is its first tab, and that each session
  opens there as a tab of its own;
- that closing the first tab stops the queue, but not the session it started;
- **to keep this session open**, since the queue's messages come here;
- that the same list, given again, restarts the queue.

## 4. When the queue writes to you

- **A message that it is waiting on an issue**: pass it on, with the issue's URL
  and who holds it. The operator either leaves it to whoever is working on it or
  resolves it in a session of their own. The queue is still running.
- **A message that it is done, or that it stopped**: when it stopped, read the
  end of its log with `hc read <address>` and report why. Once the cause is gone,
  the operator runs the command the tab shows, or you start the same list again.
- **A note that its terminal exited**: the tab was closed. After one of the
  messages above, that is nothing to report. Before, the queue ended with it:
  tell the operator, and offer to start the same list again.
