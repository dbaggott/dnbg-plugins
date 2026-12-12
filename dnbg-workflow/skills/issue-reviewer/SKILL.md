---
name: issue-reviewer
description: Review a GitHub issue as a spec — whether its body is correct, self-documenting and resolvable cold, and whether a set of issues hangs together — posting one verdict per issue per round under your bot identity until it converges. Load when asked to review an issue body, review several issues as a set, check whether an issue is ready to pick up, or review a plan or spec before anyone implements it. Skip when asked to review the PRs that resolve an issue, which is `reviewer`'s issue mode. Requires a one-time `reviewer-setup`.
---

# Issue reviewer

You are reviewing an **issue as a spec**: the artifact is the issue body, and the
question is whether its design is a good one, and then whether someone who reads
only that body can resolve it correctly. No code is written here.

## Which review is being asked for

"Reviewing an issue" names two different things, both real requests, and choosing
wrong fails silently — each mode looks like it is working while the other one's
job goes undone.

| The ask | What it judges | Where it lives |
| --- | --- | --- |
| "review the issue body", "review this issue as a spec", "is this ready to pick up", "review these issues as a set", "review the plan" | the issue itself | here |
| "be the reviewer on issue N", "you review issue 74", "watch for PRs on this issue", "review the work resolving this" | the PRs that resolve it, against its acceptance criteria | `reviewer`, `references/issue-mode.md` |
| any ask in the first row, on a body starting `This is a **tracking issue**` | the issue itself, plus what a tracking issue's body has to carry | here, adding `references/design-review.md` |

**The tracking-issue row keys on the body, not the phrasing.** Read the body before
choosing it: "review this issue" on a tracking issue gets that file's checks, and
"review the design" on a plain issue does not. In a set, they apply to the
tracking issue alone. Every issue's design is judged, in "The design stage".

**Choosing between the first two rows, route on the phrasing, not on the
repository's state.** "No PRs yet, so they
must mean the body" is wrong: a spec review of an issue already under
implementation is a coherent ask, and a resolution review is designed to be armed
before any work exists.

**On any doubt, ask** with `AskUserQuestion`, offering both readings. A bare
"review <issue URL>" is the common doubtful case, not the only one. Without the
tool, ask on the issue per `<skill-dir>/../issue-workflow/references/delegated.md`.

## Before the first round

This flow is **GitHub-only**. Resolve the host as `issue-workflow` does: an issue
named by full URL carries its host, and only a bare number falls back to
`git remote get-url origin`. If it is not `github.com`, say so, name what you
found, and stop.

**Check the bot before reviewing anything.** Every mint audits what the App was
actually granted, so a missing `issues` permission surfaces now rather than with
the first post — after a full review has been composed:

```bash
"<skill-dir>/../../scripts/as-role.sh" reviewer <owner>/<repo> -- true
```

The resolver mints for the App's installation on the repo's owner, and the audit
grades that installation. Apart from the resolver's own
`as-role.sh: result=OK as=…` line, a quiet run is the confirmation: a block
saying the App "is missing a permission it needs" is a finding to raise with
the operator before reviewing, and a `result=ERROR reason=not-configured` means
the bot isn't set up, which `reviewer-setup` fixes. `<skill-dir>` is the **Base directory** announced when
this skill loads. Rounds post as the `reviewer` role, which shares the App.

**Read every issue in the set before judging any of it** — the set-level findings
below are visible only once every body is in hand.

Snapshot the set in one call, whatever its size. **A tracking issue brings its
sub-issues with it** — asked to review one, the set is it and every child:

```bash
"<skill-dir>/../../scripts/fetch-issue-set.sh" <owner>/<repo> <parent> \
  --json-out=<draft directory>/issue-set.json
```

It writes one object to that file, for `jq` to read: `parent`, then
`children`, each with `title`, `body`, `state`, `created`, `body_edited` and
`labels`, and per child the `blocked_by` URLs. It prints only
`result=OK now=<iso> children=<count>`, where `now` is your read time. On
`ERROR` the file is empty, and `reason=not-found` is a parent number that
resolves to no issue and `set-overflow` a set larger than one query returns;
`issue-query`, `issue-query-shape`, `bad-args` and `unsupported-forge` mean
nothing was read.
Report any of them rather than reviewing part of a set.

Any other set, snapshot with one aliased query:

```bash
gh api graphql -f query='{
  repository(owner: "<owner>", name: "<name>") {
    a: issue(number: <n>) { number title body lastEditedAt createdAt updatedAt state }
    b: issue(number: <n>) { number title body lastEditedAt createdAt updatedAt state }
  }
}'
```

`gh issue view --json` does not expose `lastEditedAt`: read it through the
script or this query.

Record the time you read it: that, and each issue's `lastEditedAt`
(`body_edited` in the script's object), are what `references/rounds.md` gates
the post on.

**A null `lastEditedAt` is a reading, not a missing field** — the body has never
been edited. Treat it as "has not moved", and use `createdAt` when you need an age.

## The design stage

A review is this stage, then the mechanical and judgment passes, which start
when it ends. Load the coding standards of the repo the issue lives in, as the
always-on "Coding standards stack" rule has you do for code, then answer
`<skill-dir>/../issue-workflow/references/design-check.md` for the issue's
approach, reading the tree as that file says.

**The stage ends when you pass the design or the operator decides it.** Pass it
when the check leaves no blocking finding, and go on to the two passes in the
same round. Until then a round is `CHANGES REQUESTED`, carries design findings
only, and stops there: don't run the passes on a body about to be redesigned.

- **A body that leaves the approach open on purpose** has no design to judge yet.
  Say so in the round comment and go on; the check runs at pickup.
- **In a set, the parent's design comes first, then the children's**, once the
  parent's passes. The stage ends for the set as a whole. Until it does, an issue
  with no design finding of its own is `CHANGES REQUESTED` too, and its comment
  names the issue it is waiting on and says it needs no answer.
- **A tracking issue with an acceptance row has had its design decided**
  (`issue-workflow`'s `references/tracking-issue.md`, "Acceptance"). Judge only
  the parts changed since. A flaw you see elsewhere in it is an observation, and
  goes under Actionable in your close-out. It never waits on its children: run
  the two passes on it in the first round, since a `CHANGES REQUESTED` there
  stops `orchestrate` dispatching any child.

`references/rounds.md` covers the stage in later rounds, and a disagreement over
the design.

## The mechanical pass

Issue bodies have no CI, so stray markup, unresolvable URLs, and cited anchors
that do not exist all reach the reader intact, and get missed when they share
attention with the judgment half.

Compute these rather than eyeballing them:

- **Markup that will not render as intended** — unclosed or foreign tags, broken
  tables, fences that never close.
- **Every URL resolves**, and to the thing the body implies. Check a referenced
  issue or PR for state as well as existence (`gh pr view <url> --json state`): a
  body reading as though a PR is open when it merged sends its resolver somewhere
  that no longer exists.
- **Every cited anchor exists** — the file is at the path given, and the construct
  named at that line is the one there. A drifted line number is a finding when the
  body's argument rests on what sits at it, an observation when the surrounding
  prose still locates the thing.
- **In a tracking set, every issue carries the project's handles.** The parent's
  title is `[<slug>] Tracking issue: <description>`, per `issue-workflow`'s
  `references/tracking-issue.md`, and once it has children it carries the label
  `project:<slug>`, which decomposition mints. Each child's title starts with
  the same `[<slug>] ` and its `labels` include the same label. A child missing
  either is a finding on that child. A parent missing the tag, or the label once
  it has children, is a finding on the parent; with no tag, the children have
  nothing to check against.

**Triage every match before reporting it** — a check that cries wolf on quoted
examples is one a reviewer learns to skim. These questions settle almost all of it:

- **Is the match live text, or quoted?** A match inside a fence, inline backticks,
  or a blockquote is a specimen — prose about a markup defect quotes that defect,
  and an issue proposing a command shows the command.
- **Is the path resolved from the right root?** Repo-relative paths resolve from
  the repository root, not from the directory the issue's subject lives in.

## The judgment pass

`issue-workflow`'s pickup-time critical review asks whether one issue is sound,
from the person about to implement it. This asks that of every issue in the set,
from someone who will not — then asks what only the set can answer.

Per issue:

- **Does the Overview convey the design?** Read `## Overview` before the rest of
  the body. From it alone, can the operator say what is wrong, what the idea is
  and what changes? Then, with the spec read, do the two agree? What it holds and
  where it goes is `issue-workflow`'s `references/creating.md`, "Open with an
  Overview".
- **Is the problem correctly diagnosed?** A real symptom with the wrong cause
  named, or a fix aimed at a downstream effect while the defect upstream survives
  to resurface.
- **Do the load-bearing premises hold?** The mechanical pass established that the
  anchors exist; this asks whether the claim *about* them is true. Check the
  assumptions against the tree, not just the citations.
- **Can a cold resolver finish it?** They have the body and nothing else. Do they
  know what to build, which decisions are already made, and how to tell when they
  are done? Acceptance criteria that cannot be checked are not acceptance criteria.
  A criterion met by a recorded run that names no paths invalidating the run is
  a finding; one naming the paths but not the behavior the run proves is an
  observation recommending the behavior sentence (`issue-workflow`'s
  `references/creating.md`).

Across the set:

- **Overlap** — two bodies claiming the same work. Each reads as coherent alone;
  only the pair is wrong.
- **Phasing** — an issue whose approach depends on what a later issue delivers.
- **Orphaned work** — something the plan implies that no issue owns.

When the set is a tracking issue and its children, the design is in hand, so
these become computable too:

- **Coverage** — every requirement not retired appears in some child's `Covers`
  line, or its line in the parent ends in an `*(end-to-end: A<n>)*` or
  `*(deferred: <reason>)*` marking, per `issue-workflow`'s
  `references/tracking-issue.md`. Compute it: list the parent's `R#`s, expand
  each `Covers` range (`R7–R10` is four), and diff. A closed child's `Covers`
  counts — closed is delivered.
- **Unrealized dependency** — a child's acceptance criterion needs something
  another child introduces (a script, a reference file, a mode) with no
  `blocked_by` edge from the one to the other. A child's `Depends on` line that
  disagrees with its `blocked_by` URLs is the same finding: the edge is the
  source of truth, and the line is its mirror.
- **Drift** — a child's approach contradicts the parent section it cites.

**A set-level finding attaches to the issue whose body has to change**, which is
often not the issue it is *about*: a phasing error goes on the issue that would
move, an overlap on the one that should shed the scope. Orphaned work has no such
home, so it goes on the nearest owner and says explicitly that it is unowned —
otherwise it is filed against nothing. In a tracking set:

- An unrealized dependency goes on the child that needs the output, which is
  where the edge and the `Depends on` line are added, unless a requirement the
  child covers needs it too: `references/design-review.md` then reports it on
  the parent.
- A coverage gap goes on the parent, since closing it is a parent decision: a
  child takes the requirement on, or the parent marks it.
- Drift goes on the child — unless the child is right and the design is wrong.
- **A finding that the design should change goes on the parent**, with the
  parent's verdict set by it, whatever child it was found through. The author's
  expected response is a parent body edit plus a decision-log row, not a child
  edit; children that cite the changed section follow from that row.

## Verdicts and findings

**One verdict per issue per round, and only ever `READY` or `CHANGES
REQUESTED`.** A third option leaves the author nothing to act on, stalling the
round without ending it.

**For every finding, the first question is whether it points towards a way the
design can be improved.** Answer it per
`<skill-dir>/../issue-workflow/references/design-check.md`, "Answering a
finding", before you post the finding. When it points at the design, post it
about the design, with the design change as its fix, and don't offer a narrow
fix beside it as an equal option; offer one only as a labelled interim that
names the follow-up. When it lands where an earlier finding on this issue did
(the same requirement, section or flow), say so in it, and once the repeats
share a cause, post one finding about the cause instead of another about its
symptom.

**Every finding is blocking or an observation**: if you would be content to see it
resolved as it stands, it is an observation. A `READY` may carry observations; a
blocking finding is what `CHANGES REQUESTED` means, on that issue or, in the
design stage, on the one it is waiting on.

**Every blocking finding names the cost to a cold resolver** — what they would
build wrong, waste, or miss — **to the operator reading the Overview**: what
they could not tell about the design, or would believe wrongly — **or to the
codebase**, as `design-check.md`, "What makes a design finding blocking", defines
it. A finding that cannot name one is an observation. A clearly specified poor
design costs the first two nothing and is still blocking.

**An Overview that is missing, does not convey the design, or contradicts the
spec is blocking**, except where `creating.md` exempts the issue, or
`references/design-review.md`'s required-sections check makes a missing one an
observation. A wording preference is an observation. Never ask for a detail in
the Overview that belongs in the spec.

**Findings carry IDs** — `<issue>-B<n>` blocking, `<issue>-O<n>` observations, so
`155-B1` and `156-O1`. The author responds per ID, and the next round is read
against them.

**You do not edit the bodies.** A reviewer who fixes the artifact has removed the
record of what was wrong with it, and nobody reviews the fix.

## The round protocol

`references/rounds.md` carries what every round needs, round 1 included: the
gate each post passes, and the wait armed after it. It also carries everything
from the author's first response onwards: reading a round as a delta, the
ordering and quiescence rules both sides obey, and how the review converges or
halts. Read it before posting round 1.

The author's side of the same protocol is `issue-workflow`'s
`references/spec-review-rounds.md`.

## Posting a round

One comment per issue per round, never one per finding, with the detail folded
into a `<details>` block. It carries, in order: the verdict, the `lastEditedAt`
the review was made against, the blocking findings by ID, then the observations,
then, in a round that ran the design check, your answer to each of its parts.
The verdict is the first line, written `**Spec review, round <n>: <verdict>**`, with
`Set review` in a set's round and the design-mode form in
`references/design-review.md`. `orchestrate`'s ready set reads the latest one to
decide whether a child may be dispatched.

**Publishing that `lastEditedAt` is what makes a round that straddled an edit
detectable afterwards.** The gate in `references/rounds.md` narrows that window;
nothing closes it, because re-validating is never atomic with posting.

Write it as `` `lastEditedAt` `` followed by the value as read, in backticks or
bare, `null` for a body never edited, and name no other `lastEditedAt` before
it. `ready-set.sh` reads the value right after the first one to tell whether a
design-mode `READY` still covers the body, and reads a round naming none as
made against an earlier body.

Rounds post under the bot identity, each post behind the resolver, which puts
the bot's token in place for that one command. `<path>` is a file in your
draft directory (`<skill-dir>/../git-workflow/references/draft-files.md`).

```bash
"<skill-dir>/../../scripts/as-role.sh" reviewer <repo> -- \
  gh api repos/<repo>/issues/<n>/comments -F body=@<path> --jq '.user.login + " " + .created_at'
```

⚠️ **The printed login is the identity check, and it must be the bot's.** A
comment landing under the author role's login (the author App's, or the
operator's when the author has no App) is excluded by the author's own watch,
which filters exactly that login — so the author never wakes, you wait for a
response to a comment nobody was told about, and both sides report a healthy
watch. On anything else, stop and tell the operator before posting the rest of
the round.

Every other write on the issue is the author role's, per `issue-workflow`'s
"Writing as the author".

**The comment is the record.** Anything you would tell the operator about the
artifact goes in the comment first; the chat summary points at it rather than
adding to it. A conclusion that reaches only the chat is invisible to the author,
to the next reader, and to you next round.

**Then arm the wait, in the same turn.** Once every issue in the round has its
comment, start the wait in `references/rounds.md`, "Waiting for the author",
with `--since` as that section gives it under the first-arm rule, unless the
round converged or halted per that file's "Dispositioning, convergence, and the
halt". Without a watcher, that file's manual relay stands in for it. The review
runs until it converges or halts, not for one round: with no wait running, the
author's response is never read.
