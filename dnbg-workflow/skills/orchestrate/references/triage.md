# Orchestrate: triage and the decision log

Part of the `orchestrate` skill. Read this before answering the first question
an author asks, and answer later ones from that copy, reading it again only when
the context has been compacted since. `SKILL.md` says when one arrives.

## What you may decide alone

Escalate by default. Answer a question yourself only when the answer is one of
these, and, except under (h) and (i), the issue's recorded rationale covers the
case at hand rather than merely mentioning it:

- **(a)** applying a decision whose recorded rationale names the case at hand,
  whether it is in the issue body, in its parent's body, or in an earlier
  `Decision log:` row on the issue;
- **(b)** choosing among options the design already ranks, or taking the default
  an open question states;
- **(c)** an implementation choice that changes no interface, contract,
  user-visible behavior, or acceptance criterion;
- **(d)** ordering and scheduling of work;
- **(e)** a question of fact about the tree or the forge's state, answered by
  checking it;
- **(f)** how to meet a criterion only a main session can run, such as an
  orchestration or a run on skill text the branch changes. You run it, in this
  session, and the author records the run on the PR from what the forge shows;
  the reviewer grades the record. Before starting, ask the operator for their
  part, such as the merges, in one message. A run the PR records as deferred
  until after the first clean round (`issue-workflow`'s
  `references/resolving.md`) starts, and its ask goes out, once the reviewer's
  conditional approval is in rather than before send-to-review. The run uses
  the branch's skill text: read the changed files from the author's worktree
  in place of the installed copies, and the author's record says it ran that
  way. A branch that changes a script, a hook, or a skill a dispatched
  subagent loads needs a fresh session loading the branch instead, which you
  launch yourself, per `references/branch-loaded-session.md`: read it before
  the one message above, since it can add the permission mode to that ask;
- **(g)** a departure the issue's own requirements or acceptance criteria
  force. The row's **Answer** quotes the requirement or criterion and says why
  nothing else meets it; that quote is the recorded rationale. It escalates
  when more than one change would meet the requirement, since the design does
  not rank them, and when it breaks another of the issue's requirements, or a
  part of its described approach the forcing requirement does not bear on,
  since choosing which of the issue's own statements gives way contradicts the
  design;
- **(h)** a protective addition: on an input or state that this issue's own
  change introduces or makes reachable, such as a new config syntax, file or
  code path, and whose handling the issue does not specify, it replaces a
  silent wrong outcome (a typo accepted, a false clean report, a setting
  overwritten) with a correct one or an explicit error, warning or refusal.
  Every case the issue specifies still behaves as the issue says, and the
  addition is the check and its error, warning or refusal alone: no flag,
  option, step or other output, on this path or any other. A check that refuses
  input an interface accepted before the issue is not (h), even one that
  catches a typo, since callers may depend on what it accepted. The row's **Answer**
  names the new input and the silent wrong outcome;
- **(i)** a degenerate-case departure: in a state the issue's design did not
  consider, following it literally produces a choice, prompt, option or output
  whose own stated effect has nothing left to act on, or that behaves
  identically to another one the same surface offers. The departure removes
  that element in that state alone: of two identical elements, the one whose
  distinguishing effect is the one that emptied, keeping the other as it is.
  Every state the issue describes still behaves as written, every acceptance
  criterion is still met as written, and nothing new is added to what the user
  sees or runs: no flag, option, step, prompt, label or message. A test, or a
  documentation line describing the departure, is not something added. An
  element a caller invokes or parses, such as a flag, subcommand, exit code or
  output field, is not (i), since callers may depend on it in every state. The
  issue *considered* a state when its text names that state or says how the
  surface as a whole behaves in it; a rule stated for each row or item, or a
  blanket word such as "always" or "every", does not name a state. The row's
  **Answer** names the state and the element removed, with the element it
  duplicates or the effect that emptied.

Everything else escalates, and these always do: a change of scope, a choice
between competing values, and anything that contradicts the design other than a
departure (i) covers. Unless (g), (h) or (i) covers it, so do a change to an
external contract, a change to user-visible behavior, and a discovery the
issue's author could not have known about, because answering it is a new
decision rather than a lookup. The author's stop at an operator check before
review or at an operator step always escalates too: the issue reserves each for
the operator, and no design answers it. So does a design change a PR review asks
for, and a reviewer's question over a disputed design.

A departure the author reports as already built goes through this same list as
if it had asked first: being built makes nothing answerable. A question that
bundles several departures is split: decide the ones (g), (h) or (i) covers,
escalate the rest in one question, and answer the author once both parts are
settled.

When the issue is a child of a tracking issue whose decisions state an
escalation allowlist of their own, that decision is the authority instead, and
(g), (h) and (i) apply under it only where it names them. A difference between
the two is itself an escalation.

## The row

Every answer, escalation outcome, and application of a prior decision is one
comment on the issue. Its first line is fixed, so a scan can grep for it:

```
Decision log: <ID> — <state>
```

- **`<ID>`** is the decision the row records or applies. Cite an existing ID
  when there is one: a `D#` or `Q#` the issue or its parent defines, or the ID
  of an earlier row. A plain issue's sections carry no IDs, so a row applying
  one cites its heading, as in `Decision log: Proposed approach — applied`. A
  new decision takes the next unused `<n>-D<k>` on this issue, where `<n>` is
  the issue number, so it cannot collide with the parent's own IDs:
  `decision-row.sh <owner>/<repo> <n> --next-id` prints it as `next=`. It
  reserves nothing, so take it for one decision at a time, after posting the
  last one's first row.
- **`<state>`** is `proposed` for a question escalated and not yet answered,
  `decided` for an answer given, and `applied` for an existing decision applied
  to a new case.

Below the first line, in this order:

- **Question** — the `Delegated question:` comment's URL, or the operator
  comment's URL when the decision came from one. A departure reported without
  one is posted as one first (`SKILL.md`, "Wait on subagent reports").
- **Answer** — the answer, in a sentence or two.
- **Basis** — how it opens is fixed, since `merge-relay.sh` reads only that. A
  row decided under the allowlist opens with `allowlist (<letter>)`, then the
  rationale it rests on, quoted or linked; when it cites several items and one
  is (g), (h) or (i), that one comes first. A row recording something the
  operator decided or volunteered opens with `operator`, then how they answered
  (in session, or the comment's URL), or `operator, delegated at <row URL>` for
  an answer within a class of question the operator delegated to you.

A row under (a) names the decision it applies:

```
Decision log: D4 — applied

**Question:** https://github.com/<owner>/<repo>/issues/<n>#issuecomment-<id>
**Answer:** Leave the parent's body to the orchestrator; propose the change in your report.
**Basis:** allowlist (a). D4's rationale, "body edits are whole-body replaces and two writers clobber each other", names this case.
```

Post it under the orchestrator role with one call, which composes the row
above from its values, each quoted for the shell (a `'` inside one as `'\''`):

```bash
"<skill-dir>/../../scripts/decision-row.sh" <owner>/<repo> <n> \
  --id='<ID>' --state=<state> --question='<question>' \
  --answer='<answer>' --basis='<basis>' --as=orchestrator
```

`result=OK comment=<url>` gives the row's URL. A re-run reuses an identical
comment rather than posting a second, so on `reason=comment` run it once more,
and escalate if it fails again.

Under a tracking issue you orchestrate, each row is also a row of the parent's
decision-log table, which the same call writes with `--parent`, per
`references/multi-issue.md`. Orchestrating only a child, write the comment
alone: the parent's orchestrator collects it from the child
(`issue-workflow`'s `references/tracking-issue.md`, "Who writes the body").

An operator who will be away can delegate a class of question to you, such as
"take the default on anything about X". Record it as a `decided` row whose
**Answer** opens `Delegated:` and names the class, with **Question** `none,
asked at dispatch`, posted as a comment even on a tracking issue's parent, so
the rows that apply it have its URL to cite. A later question inside that class is answered as the
delegation says, with **Basis** `operator, delegated at <that row's URL>`.
Anything outside every recorded delegation escalates as before, and the
operator being away widens nothing on the allowlist. A delegation changes no
design, so under a tracking issue its table row is written as `applied`: the
call names the parent as both the issue and `--parent`, with
`--table-state=applied`.

When the operator says in session something that changes what is to be built,
without having been asked, post a `decided` row on the issue it changes before
your turn ends, with **Question** `none, volunteered in session` and **Basis**
`operator`, then their words, quoted. A later session reads only GitHub, so a
change kept in the conversation is lost at the next restart.

An escalation gets two rows: `proposed` when you ask, and `decided` with the
operator's answer when it arrives. A restart reads a `proposed` row with nothing
after it as a question still waiting on the operator.

The rows of an operator check before review cite its section heading as their
ID, `Decision log: Operator check before review — <state>`, and a `decided`
row's **Answer** opens in one of three fixed ways: the recipe, for a check the
operator requested at dispatch time; `Changes needed:` followed by the
feedback, for a round; and `Proceed.` for the proceed. A dispatch-time request
answers no question: its **Question** line reads `none, asked at dispatch`
and its **Basis** is `operator`, in session.

## The operator check before review

When the operator asks at the start of the run for an operator check before
review that the body does not declare, post it as a `decided` row before the
dispatch, with the recipe as its **Answer** (above), so a restart sees it; the
dispatch's `--promote` flag then has the author promote it into the body as its `## Operator check before review` section.

The author's stop at the check always escalates. Ask with the author's two
options, proceed or changes needed, and the URL it announced. Each outcome is a
`decided` row in the check's shape above: feedback goes to the author by
`SendMessage`, and it reworks, pushes, and stops again; on proceed it stops its
server, runs its self-review, and sends to review. This is not the knob under
`SKILL.md`'s "Dispatch the author, then the reviewer" where the operator
reviews the PR in the bot's place: the check comes before the self-review, and
the bot still reviews afterward.

Without `AskUserQuestion`, your `proposed` row for the check carries no port,
since the run's end takes the author's server with it: it names the branch,
the worktree path, and the recipe, for the operator to run themselves.

## Promote decided rows into the body

After a `decided` row, the issue body changes so a cold reader of it sees the
decision without the log: the section the decision affects, such as the
"Proposed approach" or an acceptance criterion, changes and links the row. A
decision that changes the design the `## Overview` describes updates the
Overview too.

On the issue whose question the row answers, the author makes that edit, never
you: the message carrying the answer tells it to, and a row decided before
dispatch goes in as `--promote` instead.
An `applied`
row changes nothing in the body, since the decision it applies is already there.
A round of the operator check before review changes only what its feedback
changes in a design section; cosmetic feedback and the proceed leave the body
alone, and the row stands as the record.
