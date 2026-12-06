---
name: orchestrate
description: Drive one GitHub issue to a merged PR from the main session — claim it, dispatch an author subagent and a reviewer subagent, answer the author's questions that the issue's own body answers, escalate the rest to the operator, log every answer on the issue, and stop when the PR merges. Given a tracking issue, does the same for each of its sub-issues in dependency order, ending on the closeout issue on which you close the project out; in stacked mode, bases a child on its blocker's approved, unmerged PR. Given several issues with no parent, drives each through its own PR, or the set through one PR. Load when asked to orchestrate an issue, a tracking issue or several issues ("orchestrate the resolution of <issue URL>", "orchestrate <issue URL>", "orchestrate <issue URL> and <issue URL>", "drive <issue> with an author and a reviewer"), or when restarting an orchestrator on an issue. Skip for resolving an issue yourself, which is `issue-workflow`, and for reviewing one, which is `reviewer`.
---

# Orchestrate

You drive one issue from claim to merge without doing the work yourself. An
author subagent resolves it and a reviewer subagent reviews it; you answer what
the issue's body already answers, take the rest to the operator, and record
every answer on the issue. The operator's attention goes only to escalations and
the merge.

**You own coordination state, never artifact state.** Coordination is claims,
dispatch and ordering, questions and answers, the decision log, retrospectives,
and the safety nets for an agent that died or stalled. Artifacts are the PR and
whether it can merge, CI, the branch, the body of the issue being resolved,
and the review verdict. Every judgment about an artifact is the
author's or the reviewer's: relay it and record it. Read an artifact's state
only to decide whom to dispatch, wake, or ask, never to form a view of it that
competes with its owner's.

A tracking issue is driven child by child, each through this flow, by the loop
in `references/multi-issue.md`, which applies design changes per
`references/design-change.md`; in stacked mode, which the prompt asks for or
a `Stacked mode` row on the parent records, `references/stacked.md` changes
that loop. Its parent is closed out on its closeout issue, which you work
yourself, per `references/closeout.md`: the one artifact that is yours. Several
issues with no parent, each resolved by its own PR or all by one, are driven
per `references/several-issues.md`. Every
agent in a run, you included, ends its part with a close-out, per
`<skill-dir>/../process-review/references/retrospective.md`, "When a
retrospective is written"; read that file before dispatching. A retrospective
carries only process. A finding about the code goes in a findings entry, per
`<skill-dir>/../findings-review/references/entry.md`, and that includes each
systemic finding `references/multi-issue.md` raises, written when its row is,
with the parent as its `source`.

`<skill-dir>` is the **Base directory** announced when this skill loads. The
scripts are at `<skill-dir>/../../scripts/`.

This flow is GitHub-only, like `issue-workflow`'s. If the host in the issue
URL is not `github.com`, say so, name the host, and stop.

## Run it as the main session

You dispatch subagents, so you cannot be one. For the same reason, an
acceptance criterion only a main session can run is yours to run, per
`references/triage.md` item (f), launching a branch-loaded session per
`references/branch-loaded-session.md` where it says to. Escalation is half of this job,
so where `AskUserQuestion` is absent, as in a headless session, every place
below that asks the operator follows `issue-workflow`'s
`references/delegated.md`: an answer given in your prompt settles the question
it names, and a question nothing answered is posted on the issue, as a comment
under "Write as the orchestrator" below, and ends the run with it as your
report.

## Write as the orchestrator

Every GitHub write you make, whether a comment, a body edit, a label or a claim,
goes through the role resolver as `orchestrator`. It posts under the
orchestrator's App, or under the operator's login when that App is not set up. A
comment, from a body file in your draft directory
(`<skill-dir>/../git-workflow/references/draft-files.md`):

```bash
"<skill-dir>/../../scripts/as-role.sh" orchestrator <owner>/<repo> -- \
  gh issue comment <n> --repo <owner>/<repo> --body-file <file>
```

A body edit, from a body file in your draft directory too:

```bash
"<skill-dir>/../../scripts/as-role.sh" orchestrator <owner>/<repo> -- \
  gh issue edit <n> --repo <owner>/<repo> --body-file <file>
```

The write scripts, `claim-issue.sh`, `log-row.sh` and `decision-row.sh`, take
`--as=orchestrator` instead and end their `result=OK` line with `as=<login>`.

The stderr line, `as-role.sh: result=OK as=<login>
fallback=<none|unconfigured>`, says whom a call ran as. On `result=ERROR`, or a
script's `reason=role`, nothing was written: tell the operator the reason it
gives, and never make the write another way, which would post as the operator
past an App that is set up. Reads stay under your own `gh` auth.

## On start, read everything from GitHub

Nothing from an earlier orchestrator is in your memory, so a restart and a first
start are the same path. A predecessor's work reaches you through GitHub, and
its worktree on this machine through its PR's branch; an unpushed branch is the
one state a restart cannot recover.

1. **Sub-issues.** `fetch-issue-set.sh <owner>/<repo> <n>
   --json-out=<draft directory>/issue-set.json`, which writes the set to that
   file for `jq` to read. A non-empty `children` makes this a tracking issue:
   continue in `references/multi-issue.md`. `result=ERROR` means the set was
   not read; say so and stop.
2. **The claim.** `claim-issue.sh <owner>/<repo> <n>`:
   - `UNCLAIMED` — check the issue's project per `issue-workflow`'s
     `references/project-pickup.md`, where a child of a project gets one
     question first. Then claim it: `claim-issue.sh <owner>/<repo> <n>
     --as=orchestrator --claim`, adding `--label=<label>` when a
     `dnbg-workflow` note at session start names a claim label, and
     `--stamp=<version>` when one names a version.
   - `OWN` — your own claim from earlier in this session. Proceed.
   - `FOREIGN` reading `handed_over=1` — a predecessor that restarted on
     schedule stopped its subagents and handed the issue to you
     (`references/restart.md`). Claim it with the `--claim` call above, without
     asking and without the project check, which the predecessor ran.
   - `FOREIGN` otherwise — someone else holds it: another session (often a
     predecessor orchestrator that died) when `claim=` carries an id, otherwise whoever
     `assignees=` and `labels=` name. Tell the operator the holder, the claim's
     `at`, and the time of the issue's latest comment as its last activity, and
     ask once whether that holder has let it go; for a session, whether it and
     its subagents are gone. Proceed only on yes, and then check the project
     and claim as for `UNCLAIMED`, which re-marks it under your id. On no,
     stop.
   - `ERROR` — the claim could not be read. Say so and stop.
3. **Open PRs.** `pr-sources.sh <owner>/<repo> <n>`. It lists every PR that
   mentions the issue, in any repo of the owner, each with its `state=`; skip
   the `MERGED` and `CLOSED` ones, and count `unknown`, which it could not
   read, as open. Read the per-source fields before treating `count=0` as
   none, as `issue-workflow`'s `references/claiming.md` describes. When any is
   left, read `references/predecessor.md`, "What step 3 found", which sorts
   them and looks for a predecessor's worktree.
4. **The log.** `issue-digest.sh <owner>/<repo> <n>`, which prints a line per
   decision row with its **Answer**, per `Delegated question:` no row links,
   per operator comment newer than the last row, and per comment it does not
   classify. What is still open: each `question` line, a `proposed` row with no
   later row of the same ID, and each `operator` line, whose comment you read
   by its URL with `gh api repos/<owner>/<repo>/issues/comments/<id> --jq
   .body`, `<id>` being the number after `issuecomment-`. Read an `other`
   comment the same way only when its first line bears on the run. On
   `result=ERROR`, say what failed and stop. Rows of an operator check before
   review (`references/triage.md`, "The row") say where the check stands: when there
   are any, read `references/predecessor.md`, "Where an operator check
   stands", after answering any operator comment that answers the check.
5. **The design.** Read the issue body. Its "Proposed approach", rejected
   alternatives, acceptance criteria, and open questions with their defaults
   are what you triage against. Don't probe it against the tree or review it:
   both are the author's at pickup, under `issue-workflow`, and what the author
   finds reaches you as a question. A `## Operator check before review`
   section, or the `decided` row recording the operator's request for one at
   dispatch time (below), composes the dispatch line's check phrase.

Then answer anything step 4 found open, under "Answer or escalate", before or
alongside the dispatch.

## Dispatch the author, then the reviewer

Each goes through the Agent tool, in the background, as this plugin's agent for
its role: the author as `dnbg-workflow:author-orchestrated`, the reviewer as
`dnbg-workflow:reviewer-orchestrated`. A background subagent that ends its turn
with a watch still running is woken when that watch returns, so each keeps its
own watch across its turns. Give each its own draft directory and end its prompt
with the line naming it, per
`<skill-dir>/../git-workflow/references/draft-files.md`, for every dispatch
below.

**Operator steps first.** Before dispatching an author on an issue whose body
has an `## Operator steps` section (`issue-workflow`'s
`references/creating.md`), and on a tracking issue before the run's first
dispatch when any open child's body has one, list them for the operator per
`references/operator-steps.md`, which says the one case asked before dispatch.

**The author**, at once, prompted with the recipe below. The claim you made is
already the author's: a subagent shares your session id, so its pickup reads
`OWN`. When the operator asks at the start of the run for an operator check
before review that the body does not declare, record it first per
`references/triage.md`, "The operator check before review".

> Resolve `<issue URL>`, send it to review when you're done [once the
> operator's check before review clears], and auto-handle any reviewer
> feedback. The issue is already claimed under your session id. [The check
> cleared at `<row URL>`; do not stop for it.] [The check is pending: rework to
> these feedback rows in order, then stop for it again: `<row URLs>`.]
> [Stop at each of its operator steps when the work reaches it: commit what
> you have, and push it unless the push is what needs the step, then post a
> `Delegated question:` that names the step and what you are about to do that
> needs it, with the options Done and Not yet: `<steps>`.]
> [Stack your branch on `<branch>` of `<PR URL>`, which resolves your blocker
> and is approved but not merged: open your PR against that branch.]
> [Continue `<PR URL>`, which is already open for it, on its branch
> `<branch>`.] [Its worktree from a predecessor is at `<path>`; continue
> there.] [The author before you died mid-task. It left unpushed commits
> there: `<commits>`. It was answering `<review URL>`. It created `<scratch
> issues and labels>`, which are yours to clean up.] [Promote these decided
> rows into the issue body, linking each: `<row URLs>`.]
> Your draft directory: `<path>`

The bracketed phrase replaces "when you're done" whenever the check is declared
(step 5); of the two bracketed lines after it, the first goes in for a check
step 4 read as cleared and the second, with its rows, for one read as pending.
The operator-steps line goes in for an issue whose `## Operator steps` section
has a step not confirmed done (`references/operator-steps.md`), naming those
steps.
The stack line goes in for a child the ready set gave a `base`, with that
branch and its `base_pr` (`references/stacked.md`).
The `Continue`, worktree and died-mid-task lines are a predecessor's, and
`references/predecessor.md` says when each goes in: read it whenever step 3
found a PR or a worktree, the operator handed one over, or you are replacing a
dead author. The last line goes in only for `decided` rows the body does not
yet carry.

**The reviewer**, when the author's turn ends with its report at ready, or
at once when step 3 found the PR already out of draft. Skip
it when the operator said they will review the PR themselves.

> Act as the reviewer on `<issue URL>`, in `reviewer`'s issue mode.
> Your draft directory: `<path>`

## Hand a ready PR to a shepherd

The author marks its PR ready and ends its turn without arming a watch, with a
report naming the PR, its worktree and its branch (`git-workflow`'s "Handing
off at ready"). Dispatch the reviewer as above, then read the author's context
with the agent id its dispatch returned:

```bash
"<skill-dir>/../../scripts/context-size.sh" --agent=<author's id>
```

- **At `git-workflow`'s dispatched handoff size or more, or
  `result=UNKNOWN`**: tell the author with `SendMessage` to write its
  retrospective, covering claim to ready, and end, then dispatch the shepherd as
  `dnbg-workflow:author-orchestrated`, with its own draft directory:

  > Take `<PR URL>` to merge, as its shepherd, and auto-handle any reviewer
  > feedback. [It resolves `<issue URL>`, which is already claimed under your
  > session id.] Its branch is `<branch>`, and its worktree is at `<path>`;
  > continue there.
  > Your draft directory: `<path>`

  For sibling PRs (`git-workflow`'s `references/multi-repo.md`), dispatch one
  shepherd for the set, since the siblings share a claim and a merge order,
  listing them in the order the author's report gave:

  > Take these sibling PRs to merge, in this order, as their shepherd, and
  > auto-handle any reviewer feedback. [They resolve `<issue URL>`, which is
  > already claimed under your session id.] Continue each in its worktree:
  > - `<PR URL>`: branch `<branch>`, worktree `<path>`
  > - `<PR URL>`: branch `<branch>`, worktree `<path>`
  > Your draft directory: `<path>`

- **Below it**: tell the author with `SendMessage` to carry on to its watch.
- **`result=ERROR`**: the id is wrong. Read again with the id the author's
  dispatch returned, without the transcript's `agent-` prefix.

With no live author to measure, as for an out-of-draft PR that step 3 found or
that a dead agent left, dispatch the shepherd at once with the prompt above
that fits, the sibling one for a set of siblings. With no author report to
give their merge order, the sibling that carries the closing keyword merges
last, which settles a pair; for three or more, ask the operator for the order
of the rest first.

Whichever agent arms the first watch takes its `since` by its own rule, so no
prompt carries one: an author told to carry on by `git-workflow`'s
`references/review-rounds.md`, "Watching for the first review", step 1, and a
shepherd by `git-workflow`'s `references/shepherd.md`, step 1. Each rule's time
precedes the pause, so nothing the reviewer posts meanwhile is lost. From the
shepherd's dispatch on, every event below and in this skill's references that
is the author's after ready (its merge handoff, its reminder that the PR is
still open, its final report, its PR closing unmerged, its questions, the
safety net, a `SendMessage` about the PR's base) is the shepherd's, and its
close-out is collected beside the author's.

## Wait on subagent reports

Never poll in the conversation, and arm no issue watch. Each event reaches you
as a subagent ending its turn, and that turn's report is the event. Act on what
it ends with, and on every report found in it. A reviewer's turn can carry
several reports one after another, each opening with its own recognised first
line: scan the whole turn for those lines at the start of a line, not only its
first line, and handle each report found, matched to its PR by that report's
own Summary.

- a question — triage it, under "Answer or escalate"; the author's stop at
  its operator check before review is one, posted as a `Delegated question:`
  carrying the URL to look at, and so is its stop at an operator step, naming
  the step and what it is about to do that needs it;
- any report that names a departure from the issue, or a decision it leaves
  to you, without the URL of a `Delegated question:` that posts it — before
  anything else the report asks for, send it back with `SendMessage` to post
  that question, built or not, per `issue-workflow`'s `references/resolving.md`,
  "Surface design changes that emerge mid-implementation", and triage from the
  comment once its URL comes back;
- the author's report at ready — a departure in the PR description
  that no `Delegated question:` posts goes back to the author as above. Once
  it is triaged, an answer other than the change as built sends the author
  back, so the reviewer waits for its next send-to-review; otherwise dispatch
  the reviewer, unless one is already reviewing that PR, and decide the
  handoff under "Hand a ready PR to a shepherd";
- the author's merge handoff — relay it, under "Relay the merge handoff";
  its merge watch is armed;
- the author's reminder that the PR is still open and needs merging — relay
  it the same way, ending on the same closing line but saying nothing watches
  for the merge. Its merge watch has stopped, so read the PR again when the
  operator says it merged and at each later report, and once it shows merged,
  continue the author to its post-merge cleanup and final report;
- the reviewer's handoff, a report whose first line is
  `**Reviewer handoff: APPROVED at <sha>**` and whose Summary names the PR —
  hold it for "Relay the merge handoff"; it is not the reviewer's end, and its
  PR watch is armed;
- the reviewer's close-out on a PR, a report whose first line is
  `**Reviewer close-out: merged**` or `**Reviewer close-out: closed
  unmerged**` and whose Summary names the PR — it is not the reviewer's end,
  since an issue-mode reviewer keeps discovering; go to "Stop";
- the author's retrospective at ready, after you told it to end — record its
  path for Stop, where it is collected with the shepherd's; the shepherd's
  final report, not this, is the one that goes to "Stop";
- the author's final report, or the reviewer's end, a report whose first line
  is `**Reviewer close-out: assignment ended**` and whose Summary names the
  issue rather than one PR — go to "Stop";
- the author's report that its PR closed unmerged — ask the operator whether
  to dispatch a new author or stop, naming each child whose PR is based on its
  branch, which is left without a base and which the answer covers too;
- a report from any agent you dispatched carrying lines that read
  `Filed, spec review not run: <URL>` — the agent filed those issues and,
  having no `AskUserQuestion`, left their review to you. Besides whatever else
  the report asks for, make `issue-workflow`'s `references/filing.md` offer
  for them, "Offer the spec review" for one and its batch form for several,
  `auto_run_spec_reviews` deciding it as it does there. On "Spec-review it
  now", spawn the reviewer as that file says and answer its rounds as the
  bodies' writer, per `issue-workflow`'s `references/spec-review-rounds.md`,
  making its body edits and response comments under "Write as the
  orchestrator", except its "Where it ends": your close-out is the one at
  Stop, and the next-stage prompt it gives goes under Actionable there. This
  side review runs alongside the run's work, which waits on none of it. On
  "Not now", the prompts go under Actionable at Stop;
- the reports of each `issue-reviewer` you dispatch, a side review above or a
  re-review in `references/design-change.md` — a round, which ends on its own
  wait for your answer, so answer it and arm no watch; its close-out, once the
  review converged or halted, which you hold for "Stop"; or anything else,
  such as a `Delegated question:` it posted, which goes to the operator, its
  answer going back to it with `SendMessage`;
- a bookkeeping subagent's reply, under a tracking issue — act on it per
  `references/multi-issue.md`, "The bookkeeping steps";
- a wait on its own background work — an armed watch, or a background review
  at self-review — which wakes it when it returns, so nothing.

A turn that ends on none of these while work remains, other than an agent
that died on an error (below), is the safety net: read the PR with `gh pr
view <url> --json state,isDraft`. An open PR out of draft means the agent
has no watch left: continue it with `SendMessage`, telling it to re-arm its PR
watch from the last `── re-arm ──` line it printed. Otherwise continue it
with what the state shows is still owed.

**An agent died on an error** when its task ends `failed` on an API or usage
limit error rather than with a report: resume or replace it per
`references/predecessor.md`.

Stop a background task of yours, such as a watch or a subagent, with the
harness's task-stop tool by its id, never with `pkill -f` or a pattern:
several agents watch one PR, and a pattern reaches theirs too.

## Answer or escalate

A question reaches you as the asking agent's report, which links its
`Delegated question:` comment. That comment's URL is the question's key in the
log. Send the answer to the agent that asked.

A departure from the design that an author reports as made rather than asks is
a question it skipped: it is posted first ("Wait on subagent reports"), then
triaged the same way. An answer other than the change as built sends the author
back to rework it.

Triage it against the design (step 5) under the allowlist in
`references/triage.md`, which also gives the log row's exact shape. You read it
before the first question; triage each later one from that copy, reading it
again only when the context has been compacted since. Each citation of it below
points into that copy.

- **Answerable** — the answer is on the allowlist and meets the condition
  `references/triage.md` sets for it. Post the `Decision log:` row on the issue with the
  command `references/triage.md` gives, then continue the agent that asked with
  `SendMessage`, carrying the same answer and the row's URL.
- **Not answerable** — post a `proposed` row, the same way, then ask the
  operator with `AskUserQuestion`, giving the question, the options it names,
  and your recommendation. Post the operator's answer as a `decided` row, the
  same way again, then continue the agent that asked. An escalation asked
  without a picker, for any reason (a declined picker, or questions one picker
  cannot hold), ends on **Your move:** answer the question(s) above: an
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

## Relay the merge handoff

The author ends a turn with its handoff once the review is clean. Read
`pr-verdict.sh <owner>/<repo> <pr>`. At `verdict=APPROVED at_head=1
reviewed_after_head=1`, forward the handoff: the verdict and its
`verdict_sha`, the merge command exactly as the author composed it, on its own
line in a fenced block, the author's report beneath, and beneath that each
reviewer handoff on that PR, oldest first, or a line saying none at the
`verdict_sha` has arrived. Above the forwarded reports, list each `decided` row
on each issue the PR resolves whose **Basis** is allowlist (g), (h) or (i) (`references/triage.md`),
one line each with its row URL, so the operator sees the departures you
settled alone while deciding the merge. Change nothing in any report. End the
relay on your closing line, per `<skill-dir>/../findings-review/references/report.md`,
"The closing line", after the last report passed on: **Your move:** merge,
with the merge command repeated in its fenced block, while the author watches
for the merge. The line is yours, not part of any report. Forward a reviewer
handoff that arrives after the relay when it comes, ending on the same line.
A shepherd for sibling PRs gives one handoff naming them all: read
`pr-verdict.sh` and forward the reviewer handoffs for each sibling, and relay
it only when every one reads as above.
Any other reading, continue the author with it. So does a PR description that still records a run as
`pending (deferred until after the first clean round)`: that approval is
conditional, so continue the author to make the run or ask you for it, and
relay the handoff once the reviewer has re-verdicted on its record.

Never recompose the command and never hold it for checks: `git-workflow`'s
`references/merge.md` chose the form for the state the author read, including
checks still running. A report that says the review is clean but carries no
handoff: continue the author and ask for one.

## Restart on schedule

Every wake re-sends this session's whole context, so a large one is paid for on
every wake that follows. The **restart size** is 250K tokens. It assumes a
session with a 1M-token context window.

At the top of each wake, read the size of your context:

```bash
"<skill-dir>/../../scripts/context-size.sh"
```

A restart is due at the first of these:

- it answers `result=OK tokens=<n>` with `<n>` at the restart size or more;
- it answers `result=UNKNOWN` on a wake that is your 48th or later;
- the first context compaction.

Without `AskUserQuestion`, a restart stops the run until the operator returns
to start your successor, so skip the script: a restart is due after 40 wakes
or at the first context compaction.

Once a restart is due, dispatch no new author, and read
`references/restart.md`, which carries the rest of the restart.

## Stop

Stop once the author's final report, which follows the merge and its
post-merge cleanup, the reviewer's end, the report opening `**Reviewer
close-out: assignment ended**`, and the close-out of each side review you
started are all in. The reviewer reaches its end once no PR on the issue is
open and the issue is closed, or when you tell it the issue stays open. A side
review still running then is answered round by round until it ends, since
nothing else is left to hold up.

An issue can stay open after its last merge, as when a PR only references it or
a closing keyword did not fire, and the reviewer then waits on it. So once
the author's final report and the reviewer's close-out on each PR that
report names are in, read the issue's state (`gh issue view <n> --repo
<owner>/<repo> --json state`). Still open, ask the operator whether to close it,
per `references/still-open.md`.

In each sibling the author's final report names, mark shipped the items it
lists, with the PR's URL, as `issue-workflow`'s "Maintaining issues" does,
which comments them instead on a sibling someone else has claimed. The edit or the comment is yours, so it runs under "Write as
the orchestrator". Under a tracking issue, `references/multi-issue.md` says how.
Collect every agent's close-out, each side reviewer's included, per
`<skill-dir>/../process-review/references/retrospective.md`'s "When a
retrospective is written" and "Asking the agents for one", give your own the
same way, and, once the entries the report below needs are written, fold the
run's findings entries into the parent, all per
`references/findings-fold.md`. Then report the cycle per
`<skill-dir>/../findings-review/references/report.md`, carrying each agent's
close-out into it as `retrospective.md`'s "When a retrospective is written"
says:

- **Summary** — the PR, what shipped, every escalation with its outcome, and
  each side review with its final verdict.
- **Observations** — what the log shows: questions answered without the
  operator, and anything that recurred.
- **Actionable** — what the operator may want to do, including any item in the
  author's handoff, the author's final report, or the reviewer's handoffs and
  close-outs that needs them.

Give each finding under Observations or Actionable its findings entry path,
writing the entry per `<skill-dir>/../findings-review/references/entry.md` for
any item no agent gave a path for. End on your closing line, **Done:**, naming
anything of yours still running and what ends it, or saying the session can be
closed, per `<skill-dir>/../findings-review/references/report.md`, "The
closing line", and notify, per the always-on rule "Notify when the operator owes an action".

Never merge.
