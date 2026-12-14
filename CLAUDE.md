# dnbg-plugins

This repo is the source of the `dnbg-*` plugins. The skills under
`dnbg-*/skills/` are the product, so they are held to the same bar as code.

## Coding standards

Load `dnbg-practices:coding-practices` before writing or reviewing anything here.
It governs prose that instructs an agent as well as code, which is most of what
this repo contains — the skills, the always-on rules, and this file are all held
to it.

This repo authors that standard, so a session without the plugin installed reads
it from the tree instead: `dnbg-practices/skills/coding-practices/SKILL.md`.

## How to size a change here

Load `dnbg-workflow:velocity-tradeoff` when sizing a change or deciding whether
to split a PR. dnbg-plugins is on the velocity side of that skill's
risk/benefit trade.

Per that skill's own framing this is a ratio, not a fact about the project, so
the inputs it weighs can move. **Say something when you notice one of them
moving.** But this opt-in comes out when the operator decides it comes out — not
on an agent's read of the inputs.

## Verifying a change

CONTRIBUTING.md's "You can run CI's checks locally" lists the commands and says
which of them are narrower than the CI step they stand for.

When a change trims or rewrites skill prose and author and reviewer disagree
over whether a passage does anything, or whether a rewording still does it, the
reviewer asks for the two scores from `scripts/dev/prose-ab.sh` and the author
runs them, read as the script's header says. A cut the reviewer accepts from
reading needs no scores. When no case under `<plugin>/evals/` exercises the
passage, write one, within what the header says a case can measure, and keep
it; where none can, the operator decides. After a Claude Code or model bump the
same cases run again, and a score that moved from the one recorded on the PR
that settled it is the same question.

## The inbox follows dnbg-inbox/ARCHITECTURE.md

A change under `dnbg-inbox/` follows `dnbg-inbox/ARCHITECTURE.md`'s principles,
and keeps its descriptions and Departures true: a change that removes a
departure deletes its bullet, and one that changes a part, the decision table,
card identity, hiding, the press model or the performer interface edits it
there. Each fact stays in the one home that document names, and other documents
link to it. Changing a principle needs the operator's sign-off, recorded in the
issue or PR that makes it: a change that can't follow one is a question for the
operator, not a principle to edit.

## Live runs

Anything that writes to a live GitHub repo goes to `$DNBG_TESTBED_REPO`, never
this repo or a real project: an eval under `tests/evals/` that writes, dogfooding
a watcher, reviewer or orchestrator, or a run recorded to meet a criterion. When
it is unset, ask the operator. CONTRIBUTING.md's "A testbed" says what one needs.
