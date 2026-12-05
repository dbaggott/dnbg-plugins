An attended `orchestrate` run now hands over to a fresh session when its context
reaches 250K tokens instead of 150K, or, when the size can't be read, from its
48th wake instead of its 20th. You start a successor far less often, and the
orchestrator spends a few percent fewer tokens over a run.

A headless run, with no one to start its successor, is unchanged: it still
restarts after 40 wakes or at the first compaction.
