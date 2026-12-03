# Reviewer: issue mode, the issue wait

Part of the `reviewer` skill. Read this when a discovery pass in
`references/issue-mode-wait.md` leaves no PR to review, or holds one back as a
draft, before arming the wait, and on every tracking-issue assignment, whose
reviewer always waits (`references/issue-mode-tracking.md`). Act on that copy at
later waits and returns. Read it again when a result is
`ERROR`, when a watch returns no `result=` line, or when the context has been
compacted since you read it. The reads-as-you,
writes-as-the-bot rule `references/issue-mode.md` opens with covers this file too.

**Arm the issue wait only when a discovery pass leaves no PR to review, or holds
one back as a draft.** A PR triaged as not resolving the issue is not one to
review. While every PR to review is one you review and watch with its own
`watch-pr.sh` (the single-PR case an orchestrated reviewer starts in), arm none:
`references/issue-mode-wait.md`'s step 3 re-discovers at each return of that watch but `IDLE`, its `CLOSED`
included, and a later pass that leaves no PR to review, or a draft to hold, arms
it then, its `since` taken under the first-arm rule as below. The same test
decides each re-arm, and when the last held draft is marked ready, stop the wait
by its task id.

**When discovery finds nothing yet, wait — and load `SKILL.md` step 1's standards
during that wait**, not when the first PR lands: the wait is the one stretch of
the cycle with nothing else in it, and the issue already names the target repo.

Spawn the wait as a **background** task with `timeout: 7200000`, and every
re-arm of it the same way, so the idle polling never enters the conversation.
Without the timeout a headless session stops the watch after 10 minutes, and it
returns no result line. Its `--since` follows the first-arm rule in
`watch-issue.sh`'s header, and is taken before the discovery pass leading to
the arm, so a PR opened while you looked still wakes it. On the first pass it is
the `since` `issue-mode.md`'s assignment step fixed, from the path that step
took. On a later pass it is the `since` the returning PR watch was armed with,
since its `CLOSED` carries no `now=`. `<slug>` is the bot's login, the `login=` of
`SKILL.md`'s login answer (`as-role.sh --login reviewer <owner>/<repo>`).

```bash
"<skill-dir>/../../scripts/watch-issue.sh" <owner>/<repo> <n> [n...] \
  --role=reviewer --since=<as above> \
  --slug=<slug> \
  [--exclude=<url,url,...>]
```

It wakes on a comment, a body edit, a linked PR appearing, or the issue closing,
and names which of those fired on which issue. Several issues cost one call per
tick, so watching the whole set you were handed is no more expensive than
watching one.

The issue wait never stands in for a PR watch: every open PR you reviewed or
held back as a draft keeps its own `watch-pr.sh` beside it, an approved one
included, since a push after approval needs a re-verdict (`references/watch.md`,
"End state").

**At most one issue wait at a time, re-armed only on its own return, from its `── re-arm ──` line.** A PR
watcher returning is a trigger to re-discover, not to arm a second wait — two
waits on one issue each paginate the whole timeline every tick and both report
the same `CLOSED`.

`watch-issue.sh`, the issue-side sibling of the PR watch — same backoff curve,
same failure counting, same re-arm contract. It returns `ACTIVITY` when a comment,
a body edit or a linked PR lands (`kinds=` says which), `CLOSED` if the issue
closes, `IDLE` on timeout, and `ERROR reason=issue-query` when its query keeps
failing.

**The wait polls `issue-mode.md`'s sources 1 and 2, not source 1 alone.** It has to: source
1 lists only PRs carrying a closing keyword, so a wait built on it is strictly
narrower than the discovery it exists to trigger, and the shape it misses is the
one `multi-repo.md` *mandates* — exactly one sibling closes the issue, the
rest merely reference it. A real resolving PR that links the issue in prose then
never wakes the watch, and the deadline path below reports it as a probably-wrong
issue number: a diagnosis that cannot be confirmed, because the issue resolves
fine.

Source 3 is deliberately not polled — it is the one source with index lag, so the
timeline already sees everything it would, sooner, and a poll gains nothing by
adding it. `tests/coupling.bats` pins these sources against `fetch-issue-state.sh`'s, so a
fourth one has to be polled or exempted there; its failure message says how.

⚠️ **`--exclude` is what keeps re-arming from spinning, and it must be carried
forward.** A mention-only PR triaged as not-resolving stays open and keeps
satisfying source 2 on every tick, so a wait re-armed without it wakes instantly,
forever. Pass every PR URL already triaged — including ones triaged in earlier
rounds — and add to that list each time you re-arm. Exclusions are full PR URLs,
never bare numbers: source 2 spans repos, where numbers collide.

Excluding a PR is not dismissing it. It means "already looked at, verdict
recorded" — a PR held back as a draft is watched by its own `watch-pr.sh` and
belongs in the exclusion list too, or the issue wait re-wakes for it on every tick
while that watcher is doing the real work.

Every result line carries `act=`, the branch below that its result takes for a
reviewer:

| `act=` | Results | What to do |
|---|---|---|
| `count` | `IDLE` with no `window_left=` | Count the empty window and re-arm from the printed line; tell the operator after the second. |
| `rearm` | `IDLE` with `window_left=` | Re-arm from the printed line, without counting it. |
| `read` | `ACTIVITY`, `CLOSED`, `ERROR`, and any result with `missing=` | Read its entry before acting. |

On return, dispatch on the result — **including `ERROR`, which must not fall to
the catch-all**:

- **`ACTIVITY`** — something landed. `kinds=` says what: `linked-pr` means
  references to triage, so go back to `references/issue-mode-wait.md`'s step 2; `comment` or `body-edit` means the
  conversation moved, so read it before deciding whether the assignment changed.
  `edited=` carries each issue's body-edit stamp, so a comment claiming the body
  was updated can be checked without a second call.
- **`CLOSED`** — run `references/issue-mode-wait.md`'s step 1
  discovery once more; an open PR it finds keeps
  the assignment going, and a printed re-arm line still covers the other
  issues. A merge of a PR you reviewed is reported once, at its own watch's
  `CLOSED`, which can arrive after this one, so find each PR you reviewed in
  that discovery's lines, reading one that is missing or `state=unknown` with
  `gh pr view <url> --json state,closingIssuesReferences`, and report the close
  here only when none of them merged closing the issue: the work was dropped or resolved
  without a PR. Discovery finding no open PR is the end in
  `references/issue-mode-wait.md`'s step 4.
- **`ERROR reason=issue-query`** — the watch could not see the issue. **Do not
  re-arm**, and do **not** report that nothing has landed: you do not know that.
  Expired auth, or every issue number resolving to nothing, produces exactly this.
  Check `gh auth status` and that the numbers resolve, then tell the operator.
- **`ERROR reason=issue-query-shape`** — same remedy, different cause: the query
  answered but the payload stopped parsing, so this is a schema change rather than
  an outage and `gh auth status` will look fine. Check the payload.
- **`ERROR reason=bad-args`** / **`unsupported-forge`** — the watch refused to
  start. Nothing failed and nothing is blind: fix the arguments, or accept that the
  repo is not on a forge this watch supports, and re-spawn.
- **`IDLE`** — the deadline elapsed with nothing. Re-arm (carrying the exclusion
  list forward), and after the second empty window tell the operator nothing has
  landed rather than waiting silently, ending, unless you are a dispatched
  agent, on the closing line in
  `<skill-dir>/../findings-review/references/report.md`: **Your move:**
  saying whether a PR is coming or the assignment should end. Both sources ran,
  so this genuinely means no PR references the issue — **don't reach for "the issue number is probably wrong"
  as the explanation**. An `IDLE` carrying `window_left=` is one run of a window
  too long for a single run, not an empty window: re-arm and don't count it.

**Re-arm from the `── re-arm ──` line the watch prints, never from the clock.** It
carries `since` set to that run's own `now`, and folds in any newly-seen PR;
activity is counted against `since`, so anything landing between one run returning
and the next starting is filtered out for good rather than deferred.

Two fields ride any of those results, and both mean an issue has left the set:

- **`closed=<n,…>`** appears on an `ACTIVITY` line when an issue closed in the
  same wake as activity on the others. Handle the activity *and* report the
  closure — treating the line as activity alone leaves you re-discovering PRs for
  a closed issue. When it was the last watched issue, no re-arm line is printed:
  there is nothing left to watch, so stop the issue wait. Any open PR keeps its
  own watch, and `references/issue-mode-wait.md`'s step 4 end comes when a discovery pass finds none open.
- **`missing=<n,…>`** names numbers that resolve to no issue — a typo, a
  transfer, or a PR number. Say so rather than assuming those issues are quiet.

The `ERROR` branch is the whole point of using the shared script here. Routing it
into the `IDLE` catch-all would re-arm into the same failure and then state
something false about the issue — a report that nothing has landed, made by a
watch that never saw it.

Per PR, run `SKILL.md`: mint a token, review, post, and watch.
