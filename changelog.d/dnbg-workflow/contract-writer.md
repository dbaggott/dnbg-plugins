**If you use crook, run `crook setup --hooks` after this update, on every machine
that runs agents, then restart the agents running there**: a running one can keep
showing its last card. dnbg-workflow no longer writes the labels
[crook](https://github.com/dbaggott/crook) shows as cards: crook now has hooks of
its own that do, and `crook setup` installs them. Until you run it, agents give no
cards. On Codex, trust the new hooks when it asks.

Agents still end turns on the same closing line, and crook reads it as before. If
you don't use crook, nothing changes, except that fewer hooks run and none of them
calls Herdr's `hc`.
