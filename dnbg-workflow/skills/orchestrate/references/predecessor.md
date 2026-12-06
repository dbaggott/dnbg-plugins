# Orchestrate: a predecessor, or an agent that died

Part of the `orchestrate` skill. Read this when an agent's task ends `failed`
on an API or usage limit error, when step 3 of `SKILL.md`'s "On start, read
everything from GitHub" leaves a PR that is not merged or closed, when step 4
finds rows of an operator check before review, and before dispatching an author
with any of `dispatch-prompt.sh`'s predecessor flags: an open PR that step 3
found or the operator handed over, a worktree step 3 found, or a dead author to
replace. The call and its other flags are in `SKILL.md`'s "Dispatch the author,
then the reviewer".

## What step 3 found

Read `gh pr view <url> --json state,isDraft,headRefOid,headRefName` on each PR
step 3 left, dropping an `unknown` one that now reads merged or closed, and go
by `relevance=`:

- `closes` or `sibling` — an open one is a predecessor's work, which the
  agent you dispatch continues rather than restarts: an author on a draft,
  and on one out of draft a shepherd, per `SKILL.md`'s "Hand a ready PR to a
  shepherd", with `--worktree` only for a worktree found below;
- `mention`, or `unknown` when the PR could not be read — not shown to be
  the issue's work. Name each open one to the operator, saying when one
  looks like the issue's work, and hand it to the author only if the
  operator says so.

A predecessor on this machine may also have left its worktree, and `git
worktree add` for the same branch fails on it. In the local clone of the
issue's repository, the one the author works in, run `git worktree list`: a
worktree on the PR's branch goes in as `--worktree`, so the fresh agent
continues in it.

## Where an operator check stands

Read the check's rows (`references/triage.md`, "The row") after answering any
operator comment that answers the check, since that answer becomes one of
them:

- **cleared** — a `decided` row answers `Proceed.`; it goes in as
  `--check-cleared`, and the author does not stop for it;
- **pending** — `Changes needed:` rows newer than the author's latest
  `Delegated question:` for the check, with no proceed after them: nothing
  has reworked to them. Each goes in as `--check-pending`, and the fresh
  author reworks to them in order before it stops;
- **unanswered** — a `proposed` row with nothing after it. Alone among
  escalations it is not re-asked: the server behind its URL ended with the
  predecessor, so the fresh author stops for the check again, and that
  stop's rows supersede it.

## Which predecessor flags go in

- `--pr='<PR URL>' --branch='<branch>'`, for an author, only for an open PR
  that step 3 found as `closes` or `sibling`, that the operator handed over, or
  that a dead author left.
- `--worktree='<path>'` only for a worktree that step 3 found or a dead agent
  left, after its PR's `--pr` when it has one.
- Only when replacing a dead author or shepherd, each of these that applies, or
  `--died` when none does: `--unpushed='<commits>'`, saying which worktree each
  is in when there are several, `--answering='<review URL>'` and
  `--created='<scratch issues and labels>'`.

A dead author or shepherd whose PR is out of draft is replaced by a shepherd,
which takes the same flags.

## An agent died on an error

**An agent died on an error** when its task ends `failed` on an API or usage
limit error rather than with a report. Resume it with `SendMessage`, telling it
to carry on from where it stopped, since its context survives: after a usage
limit, once the reset time the error names has passed; after any other API
error, after a few minutes. Wait on a background `sleep`
with `timeout: 7200000`, and when it returns before the reset time, sleep
again rather than resume. If it fails the same way again, ask the
operator. Dispatch a fresh agent in its role only when `SendMessage` cannot
reach it. For an author or shepherd, fill the predecessor flags from the dead
one's state: its worktree and unpushed commits (`git -C <worktree> log HEAD
--not --remotes`), which `pr-sources.sh` cannot see, the review round it was
answering, and any scratch issues or labels it created. A replaced agent leaves
no close-out: "Asking the agents for one" in
`<skill-dir>/../process-review/references/retrospective.md` says what the Stop
report does about it.
