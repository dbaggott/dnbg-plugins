# Orchestrate: operator steps

Part of the `orchestrate` skill. Read this before dispatching an author on an
issue whose body has an `## Operator steps` section, and on a tracking issue
before the run's first dispatch when any open child's body has one.

The operator is asked about a step when the author reaches it, not at
dispatch: most steps are needed late, so a dispatch-time ask is nearly always
answered "Not yet" and the author's stop asks again anyway.

A step is **confirmed done** when the latest
`Decision log: Operator steps — decided` row covering it on its issue says it
is done. A confirmed step is not asked about again.

## At dispatch: a listing, not a question

Before the dispatch, print each step not confirmed done with when the work
needs it, under its issue's URL, as plain text for the operator to read. On a
tracking issue, print every open child's steps together, once, before the
run's first dispatch, so a conflict in their order, such as a permission
changed before the setup that needed it, shows before any work. Re-dispatches
on start print the listing again. Dispatch does not wait on it.

## The early exception

A step needed before the author's first action is asked before dispatch, so a
dispatch isn't spent on an immediate stop. Judge it from the step's timing
text: the step is early when its timing names the start of the work, such as
"before starting", "before the first command" or "before any change". Any
other timing, or one that is unclear, is late, including one that falls early
in the work, such as "before the first push".

Ask with `AskUserQuestion`, the step under its issue's URL, with two options:
**"Done"**, and **"Not yet"**, which holds that issue's dispatch until the
operator confirms the step in a later row of the same ID. A split answer comes
through "Other".

## At the author's stop

The dispatch line names the steps the author stops at (`SKILL.md`, "Dispatch
the author, then the reviewer"). Its stop at one is a `Delegated question:`
naming the step and what it is about to do that needs it, and it always
escalates (`references/triage.md`). Ask with `AskUserQuestion`: "`<issue URL>` operator
step: `<step>`, needed now for `<what the author is about to do>`. Is it
done?", with two options:

1. **"Done"**: tell the author by `SendMessage` to continue past it.
2. **"Not yet"**: the author stays stopped at the step, its work committed and
   pushed and its PR still in draft.

A split answer, for a stop that covers more than one step, comes through
"Other". After "Not yet", ask nothing more: the operator says in session when
the step is done, which is a later row of the same ID, and you then tell the
author to continue. An operator who says a step is no longer needed has
changed the scope, which escalates per `references/triage.md`.

## Recording

Each answer is a row on the step's issue,
`Decision log: Operator steps — decided`, with the answer and **Basis**
`operator`, in session. Its **Question** is the author's `Delegated question:`
comment URL, or `none, asked before dispatch` for the early exception. The
latest row is the answer. The answer changes no design: it is not promoted
into the body, and a tracking issue's table row for it is written as
`applied`, with `--table-state=applied`.
