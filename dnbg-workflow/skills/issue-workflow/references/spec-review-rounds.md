# Issue workflow: answering a spec review

Part of the `issue-workflow` skill. Read this when a reviewer is reviewing your
issue bodies as specs, posting a verdict per issue per round with findings you
answer. `references/creating.md` covers writing a body in the first place; the
reviewer's side is the `issue-reviewer` skill.

This is not the review of the PRs that resolve an issue — those arrive as PR
reviews and are answered through `git-workflow`'s `references/review-rounds.md`.

## Handing the issue to its reviewer

The session that wrote the body for review — filed the issue or the tracking
issue, or decomposed a tracking issue into a set — is its author for the review
and answers every round. `<URL>` below is the issue's, or for a set the parent's, since the
reviewer takes in its children.

Read whether a reviewer is set up first, per "Is a reviewer set up?" below. On
`result=OK`, ask with `AskUserQuestion`: "Who runs the spec review?"

1. **"Spawn the reviewer (Recommended)"**: "A reviewer subagent reviews the
   issue from GitHub, and this session answers its rounds as they come back.
   You can't talk to the reviewer directly. To always spawn the reviewer
   without this question, turn on `auto_run_spec_reviews` with
   `/plugin configure dnbg-workflow`."
2. **"You start the reviewer"**: "You start it in a new session with one
   prompt, and can talk to it there. This session watches for its rounds and
   answers them."

**When the session-start context says spec reviews run without asking**
(`auto_run_spec_reviews`), don't ask, with `AskUserQuestion` or without: take
"Spawn the reviewer", saying in one line that the option is why. The review
itself is never skipped here; the one exception is an instruction the operator
gave in this session to run the reviewer in their own session, which takes "You
start the reviewer".

Otherwise, without `AskUserQuestion`, ask per `references/delegated.md`,
leaving out the option's sentence.

### Is a reviewer set up?

The reviewer role never acts as the operator, so with no reviewer bot set up a
reviewer cannot start, spawned or in a session of the operator's own. Read
which it is before asking above, and before either offer in
`references/filing.md`, with the issue's repo, or any one of a batch's:

```bash
"<skill-dir>/../../scripts/as-role.sh" --login reviewer <owner>/<repo>
```

`result=OK` means a reviewer is set up, and `result=ERROR
reason=not-configured` that none is. Any other `result=ERROR` says what is
wrong on the line printed under it. `filing.md` says what its offers do with
each; the hand-over's are below.

### With no reviewer set up

On `result=ERROR reason=not-configured` at the hand-over, ask with
`AskUserQuestion`: "No reviewer bot is set up, so nothing can review <URL> yet.
Set it up now?"

1. **"Set up the reviewer bot"**: "Create the reviewer's GitHub App with
   `reviewer-setup`, then choose who runs the spec review."
2. **"Stop here"**: "Nothing is reviewed, and the next stage waits for the
   review."

On "Set up the reviewer bot", load `reviewer-setup`, then run the read again:
on `result=OK`, ask "Who runs the spec review?", and on anything else go on as
"Stop here" does. On "Stop here", stop short of the next stage: ask no
acceptance question, give no next-stage prompt, and after decomposing keep the
parent's claim, since no review has ended and the set's is still owed. End on
the closing line in `<skill-dir>/../findings-review/references/report.md`, "The closing line":
"**Your move:** set up the reviewer bot with `reviewer-setup`, then, in a
**new** session: `review <URL> as a spec`. This session is not watching for the
review: tell it when the first round is posted, and it answers."

Without `AskUserQuestion`, post that question per `references/delegated.md` and
stop. Never go on without the review.

On any other `result=ERROR`, give the operator its `reason=` and the line
printed under it, and stop as "Stop here" does, the closing line naming that
fix in place of `reviewer-setup`.

### Spawn the reviewer

On **"Spawn the reviewer"**, dispatch `issue-reviewer` with the prompt
`Review <URL> as a spec.`, per
`<skill-dir>/../git-workflow/references/spawned-reviewer.md`, "On a PR or an
issue body", which also covers its questions, its failures and its close-out.
Each round reaches you as its report, which ends on its own wait for your
answer, so answer it per "Answering" and arm no watch.

### You start the reviewer

On **"You start the reviewer"**, in one turn, in this order:

1. Read each issue's `updated_at` (`gh api repos/<owner>/<repo>/issues/<n> --jq
   .updated_at`), for the issue or the parent and every child of a set, and keep
   the latest. No reviewer has acted yet, so it stands in for the first-arm
   rule's noted time, and it is not earlier than your own last body edit.
2. Arm the watch in `references/spec-review-wait.md` over the same issues,
   with that `updated_at` as `--since` under the first-arm rule.
3. Tell the operator, in these words, as the closing line in
   `<skill-dir>/../findings-review/references/report.md`, "The closing line": "**Your move:** start
   the reviewer in a **new** session: `review <URL> as a spec`. Leave this
   session open: it answers the reviewer's findings, and it is already watching
   for the first round, so there is nothing to tell it."

### Reaching the review without a hand-over

A session that reaches the review without having handed it over — asked to
answer it cold, or sent here from a pickup — notes the `updated_at` of step 1,
then reads the comments, and goes by the first of these that fits:

- **Every issue's latest verdict is `READY`**: go to "Where it ends".
- **No verdict has been posted**: hand the issue over from the top of
  "Handing the issue to its reviewer".
- **Otherwise**, answer the latest round per "Answering" if it is unanswered,
  then ask whether a reviewer is still running. If one is, wait for it per
  `references/spec-review-wait.md`: from the response after one, as in step 2
  without one. If not, a spawned reviewer having gone with its session, hand
  over from the top.

## What a round looks like

One comment per issue, carrying a verdict — `READY` or `CHANGES REQUESTED` — the
`lastEditedAt` it was reviewed against, and findings with IDs: `<issue>-B<n>`
blocking, `<issue>-O<n>` observations. `CHANGES REQUESTED` means at least one
blocking finding, on that issue or on one its design waits on; observations do
not block a `READY`.

Check that published `lastEditedAt` against your body's current value, read
with this query, since `gh issue view --json` does not expose the field:

```bash
gh api graphql -f query='{ repository(owner: "<owner>", name: "<name>") { issue(number: <n>) { lastEditedAt } } }' \
  --jq '.data.repository.issue.lastEditedAt // "null"'
```

If the body moved after the round's value, the round straddled an edit and was
made against text you have already replaced — say so rather than answering
findings that may no longer apply.

## Answering

**Edit the body first, then comment.** The comment is the receipt for edits
already made. Reversing it makes the reviewer read a body that does not yet carry
what you claimed, and report a fix missing that is not. Both go up as the author
(`SKILL.md`, "Writing as the author"), each drafted in your draft directory
(`<skill-dir>/../git-workflow/references/draft-files.md`):

```bash
"<skill-dir>/../../scripts/as-role.sh" author <owner>/<repo> -- \
  gh issue edit <n> --repo <owner>/<repo> --body-file <body-file>
"<skill-dir>/../../scripts/as-role.sh" author <owner>/<repo> -- \
  gh issue comment <n> --repo <owner>/<repo> --body-file <response-file>
```

`<skill-dir>` is this skill's Base directory.

**Respond per finding ID**, dispositioning each one:

- **Fixed** — point at what changed in the body. The reviewer reads the diff, so
  the response need not reproduce it.
- **Rejected, with reasoning** — a legitimate outcome, not a stalling move. A
  reviewer who accepts the reasoning converges on it.

Either one carries the finding's `Design:` line.

A finding answered with neither is undispositioned, and a round of those is what
halts the review.

**For every finding, the first question is whether it points towards a way the
design can be improved**, before you choose between the two: answer it per
`references/design-check.md`, "Answering a finding".

**A `CHANGES REQUESTED` with no finding on that issue needs no answer.** It is
waiting on the issue its comment names (`issue-reviewer`, "The design stage").

**A `Design decided:` comment from the reviewer is the operator's answer to a
design disagreement.** Record the decision and its reason in the body, with the
design change when the reviewer's design was chosen, then respond as to a round.

**A fix goes in the spec.** The Overview changes only when the design it
describes does, or when the finding is about the Overview itself.

Under the "You start the reviewer" hand-over, wait for the next round per
`references/spec-review-wait.md` once the response is posted; a spawned
reviewer's report ends on its own wait, so there is nothing to arm.

Once a tracking issue's children are filed, a response that applies a
decision-log row edits each child the row reaches to match first, then the
parent, whose edit changes the entries and sets the row's state to `applied`.

**Do not edit the body again after posting the response.** The body is quiescent
from that moment: the receipt is fixed and the reviewer is reading against it. An
edit you genuinely need afterwards opens a **new round** — make it, then say so in
a fresh comment.

**A fix that edits another issue already at `READY` reopens that issue's round**,
as when a finding on one child is fixed in a sibling. Make the edit and post its
note, with the two commands above on the sibling's number, before the response on the issue that carried the finding, so the response
stays your latest post, and add that issue to the watch. The note names the
finding, by its ID and the URL of the comment carrying it, then the section that
changed, and ends `No blocking findings were open here.`

> Edited "Acceptance criteria" for `281-B2` (<comment URL>). No blocking findings were open here.

## Where it ends

The review converges when every blocking finding is dispositioned and the reviewer
accepts the disposition; the final verdict says so. It can also halt — a round
that disposes nothing new leaves the remainder as an operator decision.

Fold anything the review established that changes what a resolver should build
into the body, per "Maintaining issues" in `SKILL.md`: a fact living only in a
comment is invisible to the handoff.

That end is your close-out, on the author's side. Report the review per
`<skill-dir>/../findings-review/references/report.md`, writing no findings
entries, since a round's observations are settled in the round: Summary names
each issue and its final verdict, and says what changed in its Overview since
the operator approved it, or that nothing did; Actionable names, at a halt,
what is left for the operator. Close out with `role: spec-author` and the
issue's URL, or the parent's for a set, as `issue:`. With retrospectives on, run
`"<skill-dir>/../../scripts/write-retrospective.sh" --begin` and follow what it
prints. With them off, follow
`<skill-dir>/../process-review/references/retrospective.md`, "When a
retrospective is written".

Then, once the review has converged, end on the next stage, by the first of
these that fits. Each exit says that GitHub now holds everything the next stage
reads, gives the prompt to paste, and recommends a fresh session for it, since
that stage reads its state from GitHub rather than from this conversation. A
tracking issue is one written to `references/tracking-issue.md`'s shape; any
other issue is plain.

- **A set under a tracking issue**, once every issue in it reads `READY`. "The
  set is `READY`. In a fresh session: `orchestrate <parent URL>`. This session
  has nothing further to do."
- **A plain issue.** "Ready to pick up. In a fresh session: `resolve <URL>`."
- **A tracking issue whose decision log already has its acceptance row.** The
  round re-checked a change, acceptance stands, and no new stage starts here.
- **A tracking issue whose round ran in design mode**, as the round comment's
  first line names. The `READY` covers only the body it was made against, so
  ask only while the body's `lastEditedAt`, read as in "What a round looks
  like", still matches the round's; a fold above that edited the body reopens
  the review instead. Ask with `AskUserQuestion`: "The design review is
  `READY`. Accept the design?"
  1. **"Accept (Recommended)"**: "Write the acceptance row, then give the
     decomposition prompt."
  2. **"Not yet"**: "Nothing is written. Any edit to the body reopens the
     review."

  On "Accept", write the row `references/tracking-issue.md`'s "Acceptance"
  gives, as a body edit with the first command in "Answering", with the round comment's URL and `operator sign-off in session`, then:
  "Accepted. In a fresh session: `decompose <URL>`." On "Not yet", write
  nothing, and ask what the operator still wants to change; picking the issue
  up later with `resolve <URL>` asks this again while the body stands
  (`references/project-pickup.md`). Without
  `AskUserQuestion`, post the question as a `Delegated question:` per
  `references/delegated.md` and stop; the row an accepting answer writes names
  the URL of the comment carrying it as where the sign-off was given.
- **A tracking issue whose round ran in plain spec mode.** Design mode keys on
  the body's opening line, `This is a **tracking issue**`, which it lacked when
  reviewed, and acceptance needs a design-mode `READY`, so offer no picker. Say
  so; once the body starts with that line (an edit, which reopens the review),
  hand it to a reviewer again per "Handing the issue to its reviewer".
