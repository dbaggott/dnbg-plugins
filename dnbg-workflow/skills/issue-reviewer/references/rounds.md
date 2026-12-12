# Issue reviewer: the round protocol

Part of the `issue-reviewer` skill, covering the gate every post passes and the
wait armed after each round, round 1 included, and everything from the author's
first response onwards. `SKILL.md` carries the routing rule, the design stage,
the two passes, and what a verdict comment contains.

The author obeys the matching half of the ordering and quiescence rules below,
from `issue-workflow`'s `references/spec-review-rounds.md`, which is what lets
each side read the other's state from the issue alone.

## Re-validate before you post — as a gate, not a step

A review is not instantaneous: the body is read, verification runs against the
tree, then the verdict is composed and posted. On an issue under active editing
that gap is long enough for the author to move past what you reviewed.

Before composing the verdict, re-read `lastEditedAt` for every issue in the round
— one call covers the set, the one `SKILL.md` snapshots with: `fetch-issue-set.sh`
again for a tracking set, the aliased query otherwise. Then:

- Unmoved — post the verdict you composed.
- Moved — re-read that body and recompose its verdict against the new
  text. It is re-reviewed, not annotated with a note that it moved.

⚠️ **The re-validation must be its own call, and its result read before the
comment is written.** Issuing it alongside the post satisfies the word "before"
and none of its purpose: the answer arrives after the comment has landed, so
nothing was gated. Reading the value is not the gate either — comparing it against
your own read time is.

What this cannot close, the watermark `SKILL.md` has every verdict publish covers.

## Read the delta, not the set again

GitHub keeps every version of an issue body but will not diff them, so take the
delta from `issue-diff.sh`, since the `lastEditedAt` your last round was made
against (`createdAt` if that was null), rather than re-reading the set cold:

```bash
"<skill-dir>/../../scripts/issue-diff.sh" <owner>/<repo> <n> --since=<that lastEditedAt>
```

A child's repo is the one in its URL, which need not be the parent's. The diff
covers the body only; a retitle or state change shows in the snapshot
query, not here. A round reads that diff and the response comment, per finding ID.
Nothing else, apart from the two cases below: a body that did not move
and a finding with no response are both answers.

**For every finding, the first question is whether it points towards a way the design can be improved**, and each response answers it in a `Design:` line, per
`<skill-dir>/../issue-workflow/references/design-check.md`, "Answering a
finding". A response with no `Design:` line, or a `none` that names no cause,
is a blocking finding,
answered by the line.

**Until the design stage ends** (`SKILL.md`, "The design stage"), a round answers
the design check again on the approach as it now stands. The round that ends the
stage runs the mechanical and judgment passes on the whole body, since no round
has yet.

**After it, an edit that changes the approach is judged by the whole approach.**
A fix that adds a condition, a case or an exception changes it. Before a `READY`,
answer `<skill-dir>/../issue-workflow/references/design-check.md` for the
approach with the edit in it, not for the diff. A fix can close its finding and
still be the sign that the model is wrong: the finding is then about the model,
not the new condition. In a tracking issue with an acceptance row, this covers
only the parts the edit touches.

## Ordering, and what a response means

**The author edits the body, then comments.** The comment is the receipt for edits
already made, so a response claiming a fix the body does not carry means the two
landed out of order — not that the fix is missing.

Check that before reporting a fix absent: compare the issue's `lastEditedAt`
against the response comment's `createdAt`. An edit stamped *after* the comment is
the out-of-order case; say so and re-read, rather than reporting a false "not
fixed" the author has to disprove.

**The body is quiescent once the response comment lands.** An author who edits
again after responding has opened a **new round**, not amended the old one, and
says so in a fresh comment. Otherwise the receipt stays unchanged while the
artifact moves under it.

A body edit on an issue you had at `READY`, with or without the author's note on
it, opens a round there like any other: read its delta through `issue-diff.sh`
and post a verdict.

## Dispositioning, convergence, and the halt

A finding is **dispositioned** when the author has fixed it or rejected it with
reasoning. Both are legitimate: **a rejection you accept is convergence, not a
loss.** One rebuttal each per disagreement — if it still stands after the author's
answer, it goes to the operator rather than to a third exchange.

**Over a design finding, that is a question, not a halt**, in the design stage or
after it. Ask the operator with `AskUserQuestion`, the author's design as one
option and yours as the other, or without the tool per
`<skill-dir>/../issue-workflow/references/delegated.md`. Ask it too when a round
with a design finding open disposes nothing new. Post the answer on the issue at
once, as a comment whose first line is `Design decided: <the choice>`, then wait
per "Waiting for the author", that comment being your round's first under the
first-arm rule. The author records the decision in the body, with the change when
yours was chosen, and answers. The decision settles that finding only: the design
stage ends once no other design finding is open and, in a set, every design has
been judged.

**Converged** when every blocking finding is dispositioned and you accept the
disposition. Post the final verdict and stop.

**Cap the unproductive rounds, not the total.** A round that disposes findings and
raises new ones from probing the fix is the protocol working, and a flat limit
ends exactly that round. Halt when a round produces no newly-dispositioned
finding, or re-litigates one already settled, with no design finding open — then
post what remains as needing an operator decision, say that is what you are
doing, and stop. Never an open loop, and never a halt on a round that was still converging.

**Convergence or a halt is your close-out.** Report the review per
`<skill-dir>/../findings-review/references/report.md`, writing no findings
entries, since a round's observations are settled in the round:

- **Summary**: each issue, its final verdict, and how many rounds it took.
- **Observations**: a rejection you accepted, with its reasoning, or a pattern
  across the issues worth knowing.
- **Actionable**: at a halt, each finding left for the operator to decide, and
  each flaw you saw in the accepted part of a tracking issue's design.

Close out with `role: issue-reviewer`. With retrospectives on, run
`"<skill-dir>/../../scripts/write-retrospective.sh" --begin` and follow what it
prints. With them off, follow
`<skill-dir>/../process-review/references/retrospective.md`, "When a
retrospective is written".

## Keeping the issue readable

Rounds accumulate on a body people still have to read. One comment per issue per
round, detail in `<details>`, and at convergence minimize the intermediate rounds
so only the final verdict stays expanded.

`minimizeComment` takes the comment's node id and a classifier, `RESOLVED` being
the one that fits a superseded round; `unminimizeComment` reverses it. The bot may
minimize both its own comments and the author's, which
`IssueComment.viewerCanMinimize` confirms per comment.

```bash
"<skill-dir>/../../scripts/as-role.sh" reviewer <repo> -- gh api graphql -f query='mutation($id: ID!) {
  minimizeComment(input: {subjectId: $id, classifier: RESOLVED}) {
    minimizedComment { isMinimized minimizedReason }
  }
}' -f id=<comment-node-id>
```

## Waiting for the author

Spawn the wait as a **background** task with `timeout: 7200000`, and every
re-arm of it the same way, so idle polling never enters the conversation.
Without the timeout a headless session stops the watch after 10 minutes, and it
returns no result line. Its `--since` follows the first-arm rule in
`watch-issue.sh`'s header: the `created_at` the post printed beside the login for your round's first comment.

```bash
"<skill-dir>/../../scripts/watch-issue.sh" <owner>/<repo> <n> [n...] \
  --role=reviewer --since=<your round's first created_at> \
  --slug=<slug>
```

`<slug>` is the bot's login, the `login=` of
`"<skill-dir>/../../scripts/as-role.sh" --login reviewer <owner>/<repo>`. It is
the login the watch ignores, matched against both `<slug>` and `<slug>[bot]`;
passing the bot's is what stops your own round waking you. Watching
the whole set costs one call per tick, so waiting on every issue you were handed
is no more expensive than waiting on one.

The result line's `act=` is `count` on an `IDLE` that came back empty and
`rearm` on one cut short at the ceiling, as the `IDLE` entry below handles
them. On every other result, and on any naming a `missing=` issue, it is
`read`: the entries below decide.

Dispatch on the result — **including `ERROR`, which must not fall to the
catch-all**:

- **`ACTIVITY`** — `kinds=` says what landed. `comment` is a response to read,
  except one whose first line is `Usage:`, a close-out's usage record, which
  needs no answer;
  `body-edit` without a comment is the new round the quiescence rule above says
  the author still owes a comment on. `edited=` carries each issue's body-edit
  stamp, so the ordering check costs no extra call.
- **`CLOSED`** — the issue was closed rather than answered. Say so and stop.
- **`IDLE`** — the deadline elapsed. Re-arm; after a second empty window, tell the
  operator nothing has landed rather than waiting silently, ending, unless you
  are a dispatched agent, on the closing line in
  `<skill-dir>/../findings-review/references/report.md`, "The closing line": **Your move:**
  naming the response the watch waits on. An `IDLE` carrying
  `window_left=` is one run of a window too long for a single run, not an empty
  window: re-arm and don't count it.
- **`ERROR reason=issue-query`** — the watch could not see the issue. **Do not
  re-arm**, and do not report that the author has not responded: you do not
  know that. Check `gh auth status` and that the numbers resolve, then tell the
  operator.
- **`ERROR reason=issue-query-shape`** — the query answered but the payload
  stopped parsing, so auth will look fine. Check the payload.
- **`ERROR reason=bad-args`** / **`unsupported-forge`** — the watch never started.
  Fix the arguments, or accept the forge, and re-spawn.

**Re-arm from the `── re-arm ──` line the watch prints, never from the clock.** It
carries `since` set to that run's own `now`; activity is counted against `since`,
so anything landing between one run returning and the next starting is filtered
out for good rather than deferred.

`missing=<n,…>` on any result names numbers that resolve to no issue — a typo, a
transfer, or a PR number. Say so rather than reporting those issues as quiet.

**A dead watch is not a quiet issue.** The watch lives in this session, so a
background task returning no result line at all — killed, session ended, reloaded
— is blindness rather than silence, and it looks identical to a round nobody has
answered. Re-read every watched issue's state and `lastEditedAt`, and take the
`issue-diff.sh` delta above, before concluding anything.

## When the watch is unavailable: the manual relay

Without a watcher the protocol still runs, with the operator carrying the wake:
you post the round and report that findings are up, the operator prompts the
author, and the operator tells you to look again. Verdicts, finding IDs, ordering,
delta reads and convergence are unchanged, because all of them live on the issue
rather than in either session.

**Re-read the bodies when prompted rather than trusting the relay** — a relayed
summary is the "author claims fixed" case the ordering check exists for, one step
further removed.
