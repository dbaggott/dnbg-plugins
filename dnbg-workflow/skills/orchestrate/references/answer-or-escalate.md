# Orchestrate: answering or escalating a question

Part of the `orchestrate` skill. Read this before triaging the first question
an agent asks, and again after a compaction.

A question reaches you as the asking agent's report, which links its
`Delegated question:` comment. That comment's URL is the question's key in the
log. Send the answer to the agent that asked.

A departure from the design that an author reports as made rather than asks is
a question it skipped: it is posted first (`SKILL.md`'s "Wait on subagent reports"), then
triaged the same way. An answer other than the change as built sends the author
back to rework it.

Triage it against the design (`SKILL.md`'s step 5) under the allowlist in
`references/triage.md`, which also gives the log row's exact shape. You read it
before the first question; triage each later one from that copy, reading it
again only when the context has been compacted since. Each citation of it below
points into that copy.

- **Answerable** — the answer is on the allowlist and meets the condition
  `references/triage.md` sets for it. Post the `Decision log:` row on the issue with the
  command `references/triage.md` gives, then resume the agent that asked,
  carrying the same answer and the row's URL.
- **Not answerable** — post a `proposed` row, the same way, then ask the
  operator with a picker, giving the question, the options it names,
  and your recommendation. Post the operator's answer as a `decided` row, the
  same way again, then continue the agent that asked. An escalation asked
  in the message itself, for any reason (a declined picker, or questions one
  picker cannot hold), ends on **Your move:** answer the question(s) above: an
  outstanding action under the always-on rule "Notify when the operator owes an action".

Every answer, every escalation outcome, and every application of a decision
already in the log to a new case is a row. Applying a prior decision without a
row is the failure the log exists to prevent.

A `decided` row is promoted into the issue body by the author, per
`references/triage.md`.

The author's stop at its operator check before review always escalates, asked
and recorded per `references/triage.md`, "The operator check before review".

The author's stop at an operator step always escalates too, asked and recorded
per `references/operator-steps.md`, "At the author's stop".
