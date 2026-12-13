# dnbg-inbox

An operator inbox for coding agents running under [Herdr](https://herdr.dev):
a queue of cards, one per thing an agent's current turn asks of the operator,
with buttons that act on it. The design is
https://github.com/dbaggott/dnbg-plugins/issues/214.

It is not a Claude Code plugin, and the marketplace does not list it.

## Layout

- `core/`: the Go module `github.com/dbaggott/dnbg-plugins/dnbg-inbox/core`,
  whose `dnbg-inbox` command runs on the machine the agents run on.
- `protocol/`: JSON Schemas, with example files under `protocol/examples/`,
  for what crosses the boundary between the core and the agents and surfaces
  around it:
  - `item-list.schema.json`: what `dnbg-inbox ls --json` prints.
  - `act-result.schema.json`: what `dnbg-inbox act` prints.
  - `ask-label.schema.json`: the `inbox.ask` label an agent's workflow writes
    on its terminal to say what its turn asks.

## Install

On the agent machine, with Go and Herdr's `hc` on `PATH`:

```bash
GOBIN=<dir> go install github.com/dbaggott/dnbg-plugins/dnbg-inbox/core/cmd/dnbg-inbox@<commit>
```

`<commit>` is a commit of this repo: its tags name plugin releases, not Go
module versions. `<dir>` is a folder on the login shell's `PATH`, which
`zsh -lc 'echo $PATH'` (or your shell's equivalent) prints, such as
`~/.local/bin`. Herdr, started from the Dock or Finder, runs programs with
that `PATH`, without what an interactive shell adds to it (a version
manager's `activate`, for example). Go's default install folder is often
added only there.

## Use

```bash
dnbg-inbox ls [--json]
dnbg-inbox act <item-id> <action-id> [--text <text>] [--for <duration>]
```

`ls` computes the items from Herdr's terminals each time it runs; the inbox
keeps no state of its own. A `blocked` agent gets an item that jumps to it; a
`done` or `idle` agent gets one item per ask in its `inbox.ask` label for its
current turn, or, with no such label, an item showing the last lines of its
screen.

`act` carries out an effect action from an item: `reply` (`--text`),
`dismiss`, `snooze` and `snooze-agent` (`--for`, Go duration syntax such as
`15m` or `4h`, default `1h`). It recomputes the item first and prints
`"result":"stale"` without acting when the item or the action is gone.
Dismiss and snooze are labels on the agent's terminal, keyed to its turn, so
the agent's next turn brings its cards back. Navigate actions, such as `jump`,
are the surface's to run.

## The Herdr mod

`surfaces/herdr-mod/` draws the queue in Herdr: one group per agent, with
Jump and Snooze agent on its header, and the agent's cards beneath it, each
with its buttons. It runs `dnbg-inbox ls --json` on every machine that has an
agent, again whenever an agent's status, turn or labels change and once a
minute besides, and puts the item count on the Dock icon.

Install the core on every machine with agents, then, on the machine running
Herdr, link the mod into Herdr's mods folder:

```bash
ln -s "$PWD/dnbg-inbox/surfaces/herdr-mod" ~/.config/herdr-app/mods/dnbg-inbox
```

from a checkout of this repo. Herdr reloads it when its files change. Open
it with **Inbox** in the command palette, which shows it as a tab in the
current space. Herdr's own layouts are read-only and do not dock it; a
personal layout (a `layout.clone` of one) can show it as a block,
`"content": { "mod": "dnbg-inbox" }`. The Dock badge is kept while a copy of
the mod is open.

## Develop

```bash
(cd dnbg-inbox/core && go vet ./... && go test ./...)
(cd dnbg-inbox/surfaces/herdr-mod && node --test test/inbox.test.js && herdr-app check .)
```

The core's tests run against a fake `hc` and validate the examples and `ls`
output against the schemas. The mod's tests run its item handling, which
imports nothing from Herdr, against the same examples.
