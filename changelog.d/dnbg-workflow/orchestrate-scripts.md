`orchestrate` now gets three of its mechanical steps from tested scripts instead
of working them out from prose on every run: the prompts it dispatches agents
with, whether a ready PR goes to a fresh agent, and whether a merge handoff is
passed on to you.

With a merge handoff, the decisions the orchestrator made on its own are picked
out by how each logged row's **Basis** opens. A row it cannot place is listed and
marked `unclassified` rather than left out.
