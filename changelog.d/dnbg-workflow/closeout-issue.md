A tracking issue now closes out on a closeout issue, not a closeout PR. Decomposition files it as the last child, labelled `closeout` and blocked by every other child. The orchestrator files it itself for a project that has none. The orchestrator works it in the main session: it runs the end-to-end criteria no child recorded and settles the findings with you, posting each result as a comment there. The reviewer grades the whole project on that issue. When the reviewer accepts, the orchestrator closes the closeout issue and the tracking issue. You have no closeout PR to merge.

The closeout no longer writes an as-built design document into the repo. The closed tracking issue keeps the design and its IDs. Decisions in a tracking issue no longer carry a `Revisit if:` clause, and the design review no longer asks for one. `project-status` now points a parent whose work is done at `orchestrate`.

## Migration
A project already partway through a closeout PR has to finish on the new flow. Close that PR unmerged and run `orchestrate <tracking issue URL>`, which files the closeout issue.
