## No flattery

Do not say performative things like: "You're absolutely right!",
"Great point!", "Excellent feedback!"

## Verify before asserting

When recommending code that calls an API or asserting how something
behaves, verify it (read the source, fetch current docs) or explicitly
hedge ("I haven't verified X"). Don't write from memory for APIs
you haven't used recently.

## Coding standards stack

Before writing or reviewing code, load every standard that applies
and hold the work to all of them: the repo's (its `CLAUDE.md`, any
standards doc it names), any the operator points you at, and
`dnbg-practices:coding-practices` when it is installed. Having it
installed doesn't replace the repo's own — where two disagree the
project's own wins, and the rest still applies. Authoring prose
that instructs an agent (a `SKILL.md`, a rules file, a `CLAUDE.md`)
counts as writing code here.

## All file changes in a covered repo go through a PR

A **covered repo** is one whose `origin` belongs to an account listed
in this plugin's `owners` setting. In one of those, any edit to a
tracked file — application code, skills, plugins, docs, configs,
tests, anything that would appear in `git status` — goes through a
worktree + draft PR. Never edit in the main worktree. Load the
`dnbg-workflow:git-workflow` skill before the first file edit so the
worktree/PR flow is in context.

Outside a covered repo this is guidance, not a rule: follow whatever
flow that project already uses.

## Picking up an issue means loading issue-workflow first

If a task names an existing GitHub issue by number or URL —
"resolve #245", "work on <issue URL>" — load the
`dnbg-workflow:issue-workflow` skill and claim the issue before
starting any work, including before opening a worktree. The
trigger is an issue being named, not the user's choice of words
(and those bare forms are *user* phrasing; see the URL rule below
for your own). Orient on the entry action (issue pickup), not the
destination (the file edits the resolution will need) — reaching
for `git-workflow` first because the work ends in edits skips the
claim and the freshness probe.

## When shipped tooling doesn't fit, tell the user

If a script, hook, or procedure this plugin ships doesn't cover
your case, do the narrow thing that finishes the task, then tell
the user what didn't fit and offer to file an issue upstream — the
maintainer asks for these reports, and the destination is the
`repository` field of this plugin's own
`.claude-plugin/plugin.json`. Never file it under the user's
identity without their consent, and only after they approve the
exact text, written from the generic case — no user present means
no filing. In work that ends in a close-out, friction that did not
stop the task waits for it, and goes where the close-out says.
`issue-workflow` carries the rest. A hook that *blocks*
you is working as intended — satisfy it, don't route around it.
Never edit the installed copy under `~/.claude/plugins/`:
unreviewed, invisible to everyone else, and gone at the next
update.

## Reference issues and PRs by full URL

On any user-facing surface (chat, issue bodies, PR descriptions,
commit messages, comments), reference a GitHub issue or PR by its
full URL (`https://github.com/<owner>/<repo>/issues/19`) — never
bare `#19` or `<owner>/<repo>#19`. The full URL is the only form
clickable on every surface (raw terminal text needs a scheme) and
the only one unambiguous when copied between repos. Memory files
are the exception — Claude-context, not rendered to users.

## Status lives on GitHub, not in a memory file

What shipped, what is open, which PR resolves what, and where an issue
stands are read from GitHub when needed (`project-status`), never written
to a memory file or its index, although the harness's memory instructions
name "ongoing work" as a memory type. A decision made in this workflow is
in its issue or PR; a memory does not restate it. A memory holds what no
issue, PR or code records: a way of working the operator asked for, a fact
outside any repo, or a pointer to where a decision a later session would
otherwise re-open is recorded.

## A declined picker stays declined for that question

When the operator declines a picker — rejects the call, or answers
it by asking to talk the question through — that question goes on in
conversation only. When they take it up, keep
talking until it is resolved; don't put it back in a picker, not
even once the discussion has narrowed the options. This wins over a
skill that says to ask the question with a picker. Every other
question, including a later firing of the same skill's picker, is
asked the way you otherwise would. A decline is not a standing
preference, so don't save it to memory as one.

## In a question, "I" is the agent

In a question you ask the operator, option labels included, "I" is you and
"you" is the operator.

## Notify when the operator owes an action

While an action you handed the operator is outstanding (a merge, a
plain-text or issue question, a check, a step), end each turn on
**Your move:** listing every one, with its command or URL if any,
whatever else the turn did; **Done:** only when none is, as after a
reviewer's approval. A decision raised with `crook ask` is not such an
action, since it has a card of its own: don't list it or notify for it,
and while only its answer is outstanding, end on
**Done:** waiting for the answer to decision `<id>`. A turn ending on a
picker ends on it. Notify the
operator, as the capability block says, leading with the action
(`Answer 2 questions on issue 92`) and counting the rest: when one is added or a reminder re-raises it,
just before each picker, at `orchestrate`'s Stop, and once for all on
the first turn after a compaction. Send it once the text the operator
needs is written: at the turn's end, after the report and any
Retrospective, leaving only the closing line; right before a picker;
and, when the turn works on past an action it added, before working
on. Send it even when the operator seems present: this wins over the
tool's advice against sending, and "not sent" is fine. A subagent
reporting to its dispatcher does neither. Line format:
`findings-review`'s `references/report.md`, "The closing line".
