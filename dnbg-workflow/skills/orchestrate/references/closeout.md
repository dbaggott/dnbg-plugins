# Orchestrate: closing a tracking issue out on its closeout issue

Part of the `orchestrate` skill. Read this when `references/multi-issue.md`'s
loop reads `open=0`, every child but the closeout issue closed. The closeout
issue is the child labelled `closeout` (`issue-workflow`'s
`references/decomposing.md` step 4, "The closeout issue"). You work it yourself,
in the main session, since step 4 needs the operator: no author is dispatched
on it, and no PR resolves it. `reviewer`'s issue mode on the parent grades the
project on it. The parent's shape and IDs are in `issue-workflow`'s
`references/tracking-issue.md`.

`<skill-dir>` is the **Base directory** announced when this skill loads, or,
with no skill loaded, the directory holding this file's `references/`.

Every write in this file is yours, as `SKILL.md`'s "Write as the orchestrator"
describes, the follow-up issues of step 4 included. The closeout issue's
comments are the closeout's record, each opening with a first line this file
gives, so a restart reads from them which steps are done.

## 1. Find the closeout issue and read where it stands

The ready set's `closeout` names it. When it is `null`, file it now per
`decomposing.md` step 4, "The closeout issue", as the orchestrator. Claim it
with `claim-issue.sh <owner>/<repo> <closeout> --as=orchestrator --claim`, and
the same `--label` and `--stamp` as any claim, unless it reads `OWN`. A
predecessor's `FOREIGN` claim on it is re-claimed as `references/multi-issue.md`'s
"On start" step 2 re-claims a child.

Read its comments, and resume at the first step not done:

- each `**Closeout run: A<n>**` comment is a step-3 run;
- a `**Closeout findings table**` comment is step 4's table;
- the latest `**Closeout ready for project review**` comment, and every
  `**Project review, round <n>: …**` verdict and `**Closeout response, round
  <n>**` after it, are steps 5 and 6.

A ready comment already posted, on a closeout issue still open, had its
reviewer dispatched by a predecessor, which ended with that session: dispatch
one now, as step 5 does, before resuming.

A closeout issue already closed, under a parent still open, was closed at
step 7: close the parent when the latest verdict reads `ACCEPTED`, and ask the
operator otherwise.

## 2. Gather the findings into the log

Bring every finding of the project into the parent's **Findings log**, each as
one bullet in the form `references/findings-fold.md`'s "Fold the project's
findings into the parent" gives, added with one
`log-row.sh --bullet="Findings log" --as=orchestrator` call. The call adds only
the bullets the log does not already carry. The bullets come from two places:

- **The comments relayed by a child's orchestrator** that was not the parent's
  writer: those on the parent whose first line reads
  `Findings log items from <child URL>` (`issue-workflow`'s
  `references/tracking-issue.md`, "Who writes the body"), about a child in the
  set and posted by your own login, the author's or the orchestrator's: the
  `login=` of `"<skill-dir>/../../scripts/as-role.sh" --login author <owner>/<repo>`
  or of `… --login orchestrator <owner>/<repo>`, in either spelling, `<login>`
  or `<login>[bot]`. Yours covers a child run whose role fell back. Pass each
  bullet as a `--text` without its leading `- `.
- **The findings store**: every entry under the findings root
  (`<skill-dir>/../findings-review/references/entry.md`, "Where it goes"),
  across every repo's directory, whose `project:` is the parent's URL and whose
  `disposition` is `open`, which takes in entries no run folded. Skip an entry
  whose path a bullet already names.

## 3. Run the criteria no child recorded

Every `A#` the closeout issue's body lists is yours to run now, on the default
branch's head. Post each run as its own comment on the closeout issue,
opening `**Closeout run: A<n>**`, with its output and the commit it ran on.
Running a criterion is not judging it: whether a run meets its `A#` is the
reviewer's call.

## 4. Dispose of the findings log

Every findings-log entry is reviewed with the operator and gets exactly one
disposition:

- **a follow-up issue** in the entry's `repo`;
- **`Dropped, because <reason>`**;
- **`Deferred`**, which leaves its findings entry `disposition: open` for
  `findings-review` to decide later, against a fresher tree.

An entry `findings-review` already decided (its `disposition` is no longer
`open`) keeps that decision: put it in the table as it stands, and ask nothing
about it. Propose one for each other entry the way `findings-review`'s steps 2
to 4 do: re-check the
entry against the default branch, merge entries that describe one problem
(an author's and a reviewer's entry for one finding is an expected pair, in
the two cases `findings-review`'s `references/entry.md`, "Who writes an
entry", names, and makes one row), and
draft each follow-up's exact text, with **Deferred** where that skill would
propose **keep**. Draft them all first, as a table, then show the operator the
table and the exact text of every follow-up before filing any. Without
`AskUserQuestion`, the table and the follow-up texts are the question in
`<skill-dir>/../issue-workflow/references/delegated.md`, posted on the
closeout issue; file nothing until it is answered.

Post the approved table as a comment on the closeout issue, opening
`**Closeout findings table**`. It is the findings log's final state:

```markdown
| Entry | Disposition |
| --- | --- |
| 2026-10-13: export drops rows past the page size | <follow-up issue URL> |
| 2026-10-14: children diverged on date formatting | Dropped, because child 6 settled it |
| 2026-10-15: no test for the empty-archive path | Deferred |
```

Then file each approved follow-up per `issue-workflow`'s
`references/creating.md`, and write its URL into its row as soon as it is
filed, editing the comment from a body file in your draft directory
(`<skill-dir>/../git-workflow/references/draft-files.md`):

```bash
"<skill-dir>/../../scripts/as-role.sh" orchestrator <owner>/<repo> -- \
  gh api -X PATCH repos/<owner>/<repo>/issues/comments/<id> -F body=@<file>
```

A row still without a URL on resume is searched for by its title before it is
filed. A follow-up that a review round turns into a drop is closed as not
planned, citing the round:
`"<skill-dir>/../../scripts/as-role.sh" orchestrator <owner>/<repo> -- gh issue close <n> --repo <owner>/<repo> --reason "not planned" --comment "<round URL>"`.

Record each filed or dropped row in its entry, as `findings-review`'s step 5
does, when the entry is on this machine; a row whose entry is not stays in the
table alone.

When any follow-up was filed, offer the spec review for the follow-ups filed,
per `issue-workflow`'s `references/filing.md`, "Offer the spec review for a
batch".

## 5. Hand it to review

Once steps 3 and 4 are done, post one comment on the closeout issue whose first
line is `**Closeout ready for project review**`, listing each `A#` of the
parent with the URL of what records it: its step-3 run comment, or the child PR
or run that records it. Then the URL of the findings-table comment. The
reviewer grades only against the latest ready comment and what it links, so
post it last.

On the first ready comment, dispatch `reviewer` on the parent as
`dnbg-workflow:reviewer-orchestrated`, in the background, with its draft
directory line (`<skill-dir>/../git-workflow/references/draft-files.md`):

> Act as the reviewer on `<parent URL>`, in `reviewer`'s issue mode. It is a
> tracking issue, so grade the whole project on its closeout issue
> `<closeout URL>`.
> Your draft directory: `<path>`

A later ready comment in the same session needs no dispatch: the reviewer you
dispatched is watching the closeout issue.

## 6. Answer each round

Each verdict is a reviewer comment on the closeout issue, opening
`**Project review, round <n>: ACCEPTED**` or `**Project review, round <n>:
CHANGES REQUESTED**`, and reaches you as the reviewer's report. Answer a `CHANGES REQUESTED` with one comment whose first
line is `**Closeout response, round <n>**`, taking each finding by its ID:
fixed, with the URL of a new `**Closeout run: A<n>**` comment, or rejected,
with the reasoning. That comment starts the reviewer's next round.

A finding no run can answer, such as unbuilt work that a new child would own,
is an escalation, as `references/multi-issue.md`'s "Triage and the log"
describes: what to build next is the operator's call. When the answer adds or
reopens a child, give it its blocker edge from the closeout issue, per
`decomposing.md` step 4, post a response comment naming it, and go back to the
loop. It reaches this file again at `open=0`: re-run each `A#` the new work
touches, and post a new ready comment.

## 7. Close the project

On `ACCEPTED`, with every approved follow-up filed, close the closeout issue
and then the parent, without asking the operator, who approved the findings
table at step 4:

```bash
"<skill-dir>/../../scripts/as-role.sh" orchestrator <owner>/<repo> -- \
  gh issue close <n> --repo <owner>/<repo> --reason completed
```

The reviewer's watch wakes on the parent's close and ends its assignment. Go
to `references/multi-issue.md`'s "Stop" once its end, the report opening
`**Reviewer close-out: assignment ended**`, is in, and give your own close-out
there, once for the whole run, with the parent as its issue
(`references/findings-fold.md`, "Your own").
