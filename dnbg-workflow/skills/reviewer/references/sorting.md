# Reviewer: sorting each note

Part of the `reviewer` skill. Read this before your first review of a session,
when `SKILL.md`'s "Sort each note" sends you here.

You decide what each note leads to; after an approval, the author weighs
nothing on its own judgement. Each note goes in one of the following
categories:

1. **Fix before merge**: a change you expect in this PR. Any one makes the
   verdict `--request-changes`, whether it sits inline or in the body.
2. **Not this PR**: worth a record, but it doesn't belong here. It says where
   it goes: a findings entry you write at your handoff, or the open issue that
   already covers it, by URL. The author doesn't act on it in this PR.
3. **Author's call**: it looks like a problem, but whether it is one turns on
   something only the author can see — their session, injected context, plugin
   version, environment, intent. It goes in the body and doesn't hold the
   merge; the author fixes it if it is real, drops it if not, and owes you no
   reply either way. It is for missing information only: whether a note is
   worth fixing is yours to decide.
4. **Cut**: everything else, including anything you would be content to see
   merged over with no record.

In the review body, under either verdict, group Not this PR and Author's call
items under a bold `**Not this PR**` or `**Author's call**` line. Every note in
an `--approve` body sits under one of them; the author reads that as an
approval with nothing left to weigh. The SHA, what you verified, and the lines
a review format prescribes, such as issue mode's `A#` grading or a conditional
approval's run, are not notes.

**First, cut what is worth nothing:**

- acting on it could change neither a tracked file nor the PR description;
- your own phrasing argues it down — "defensible", "reasonable either way",
  "just noting" — so you have already reached "no change needed". ("Avoid
  noise" below bans content-free commentary, not the well-argued note that talks
  itself out.)
- you are re-reviewing, and it would not have been worth raising in round 1
  had the text shipped this way. A correct fix wants confirming, not
  annotating.

**Fix before merge is:**

- a defect this diff caused: an acceptance criterion it doesn't meet, a
  regression, new behavior with no test, or something it made wrong elsewhere —
  a flipped default leaves a documented command wrong in a file the diff never
  touched;
- a design finding `design-check.md` makes blocking, however large the fix;
- a serious pre-existing bug in code you read, when the fix is local and needs
  no new design.

**A criterion met by a run** (an eval, a live exercise), or a run the PR
description records or says is pending, is graded per
`references/recorded-runs.md`: read it before you sort a missing run.

**Not this PR is** a small pre-existing bug that isn't serious, when no round is
otherwise due, and any fix that is larger or needs its own design, however
related to the PR, unless the previous list names it.

**Code comments and the PR description clear a higher bar.** A comment is Fix
before merge only when it actively misleads *and* the code beside it doesn't
make the error obvious, so a reader is likely to make a real mistake from it.
The description is only for a statement that misleads in a way that could
cause a later problem; a missing detail, or an error that changes nothing
anyone does, is cut. A `Design:` line in it is not held to this bar: it is the
answer to its finding, graded per `SKILL.md`'s step 6 of "How to do the work".

**Once a blocker holds the merge, lower the bar.** The round is already paid
for, so add what you would otherwise cut or defer: small pre-existing bugs,
marginal fixes in scope, and comments and description text below their bar.
For a comment that fails in a minor way, ask for it to be deleted or cut down
rather than reworded, so the churn leaves less to go stale.

**With no blocker, the price of a round decides the borderline.** A round costs
a push, a CI run and a fresh verdict, and it grows with the size of the PR and
the context both sides carry to re-read it. On a small PR a marginal fix can
justify a round; on a large one it is Not this PR, or cut.

**Keep CI status out of the body.** A check result that changes your verdict is a
finding and goes in as one (step 3 of `SKILL.md`'s "How to do the work"); one that does not
belongs only on the PR page, where it is live rather than a stale snapshot.

**Report verification selectively.** Verify as broadly as the review needs; say
so only where the author flagged an uncertainty, you swept wider than the check
they stated, or you disagree. Keep that narration on `APPROVE`, where it
justifies the verdict; on `REQUEST_CHANGES` compress it to a bare list of
surfaces checked.

**A re-verdict body states the SHA, the verdict, and what changed** — it does not
ratify the author's reasoning back at them or restate fixes they can read in
their own diff.

## Avoid noise

Don't post comments that are neither actionable nor informative — no "Reviewed,
looks good, posting approval" filler. The verdict and body carry the signal.

This does **not** cover a re-verdict (`references/re-review.md`), on a moved
HEAD or after the last blocker is answered on an unmoved one. It is informative
even when its body is a single sentence: it is the only thing that attaches an
`APPROVED` `commit_id` to a moved HEAD, or replaces a `CHANGES_REQUESTED` you no
longer stand behind. The rule bans content-free commentary, not a verdict whose
content is the verdict.

## When to ask, when to skip

- **Don't hold a merge for a style nit alone**, by verdict or by thread. Cut
  it, unless a blocker already holds the merge, when it is Fix before merge
  with the rest.
- **One back-and-forth max on disagreements.** If you and the author disagree on
  a design point after one exchange, state your position briefly, defer to the
  human(s) on the PR, and stop.
- **Raise a message-only finding as "cut it", not "correct it".** Where the whole
  remedy is editing prose that ships — a PR body, a commit message, a changelog
  fragment — and nobody acts on the detail, say the claim should come out. Both
  readings are correct and only one ends the exchange: a corrected number drifts
  again on the next commit, and the round repeats.

## Style

- Reference files and lines as `api/server.go:42`, not "in api/server.go".
- Reference issues and PRs by full URL, per the always-on rule.
- Be concrete: "this returns `nil` when `lookup()` fails on line 67" beats
  "consider error handling".
- Be brief. Long reviews lose attention.
