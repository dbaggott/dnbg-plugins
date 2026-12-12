# Git workflow: watch results

Part of the `git-workflow` skill. Read this on the session's first return of
an author-side `watch-pr.sh`, before branching on what it said, and act on that
copy at later returns. Read it again when a result is `ERROR`, when a watch
returns no `result=` line, or when the context has been compacted since you
read it. `references/review-rounds.md` starts the watch and says how to re-arm
from its `── re-arm ──` line. At the merge stage, `references/merge-wait.md`
governs re-arming, `IDLE`, `DIRTY` and `BLOCKED cause=terminal`; the other
entries here apply there too.

## Branch on `result=`

Every result line carries `act=`, the branch its result takes for the author at
the stage the watch was armed for:

| `act=` | Results | What to do |
|---|---|---|
| `round` | `ACTIVITY`, `READY` | Read the round from the report below, or the file its `── round ──` line names when no contents follow that line (fallback: run the `── next ──` command), and go to `references/review-received.md`. |
| `fix` | `CHECKS` | Read the failure, rerunning it once if the diff doesn't touch the test, per its entry below; re-arm from the printed line. |
| `cleanup` | `CLOSED` | Go to `references/post-merge.md`. |
| `report` | `BLOCKED`; `IDLE` at the review stage; a merge-stage `IDLE` with no `merge=` | Run the checks the result's entry here or in `references/merge-wait.md` makes first (`pr-verdict.sh` on an `IDLE`, the cause read off `pr-threads.sh` and `pr-verdict.sh` on `BLOCKED`), then tell the operator, and don't re-arm. A review-stage `IDLE` with a reviewer you spawned goes by its entry instead. |
| `rearm` | `IDLE` with `window_left=`; any `IDLE` from a `--now` run; a merge-stage `IDLE` with `merge=` | Re-arm from the printed line, saying what a `merge=` field names. |
| `read` | `DIRTY`, `ERROR` | Read its entry before acting: a stacked PR's `DIRTY` is rebased rather than asked about, and the `ERROR` reasons take opposite remedies. |

After any `alive` heartbeat lines, the script prints a summary of the activity it saw as one JSON object per line — who posted what kind of thing, where, without the text. What you act on follows, from a `── report ──` line to the end. Read it in one call, on the task's output file:

```bash
sed -n '/^── report ──$/,$p' <output file>
```

In order, it holds: on the results with a round behind them, a `── round ── <path>` line, then the round as the watch fetched it with `pr-round.sh`, closed by `── end round ──` (the path line alone when the round is too large to print: read that file), or, when that fetch failed, a `── next ──` line carrying the call to run instead; then the `── re-arm ──` line; then one result line, last. Treat the returns differently:

- **`result=ACTIVITY`** — a review, comment or reply landed. Go to `references/review-received.md`.
- **`result=COMMITS`** — someone pushed to the branch. **Reviewer role only**: this role cannot tell your push from anyone else's, so it reports none of them rather than waking you on your own. A third party's push is not lost by that — it is not *announced*, but the head the re-arm carries does not advance past it, so the next round's diff still spans it. A reviewer who pushes *and* comments does wake you, as `ACTIVITY`, and that diff covers the push too.
- **`activity=1` on any burst** — comments or replies landed alongside whatever the result names. **Handle them in this same pass**, per `references/review-received.md`. Ignoring the flag is *permanent* loss, not deferral — you re-arm with `since` set to now, so anything unread is filtered out for good. `activity=0` means the burst was something else (a verdict, a check), so there is no conversation to go looking for.
- **`result=CLOSED`** — merged or closed. Stop watching and go to `references/post-merge.md`, which runs the cleanup if `state=MERGED` and closes out either way.
- **`result=ERROR reason=<source>`** — the watch itself is broken: that source failed repeatedly, so it cannot see. **Do not re-arm** — you would poll straight back into the same failure. Check `gh auth status` and the `<num>`/`<repo>` pair, then tell the operator. Unlike `IDLE` this means nothing about the PR; the watch never got a look at it.
- **`result=ERROR reason=bad-args`** — the watch refused to start because an argument could not do its job. Usually a re-arm's argument: an abbreviated `<last_head>` or `--last-verdict` value (both take a full 40-character SHA), a missing `--role`, or a trailing flag outside the accepted set. Rather than fixing a hand-built line, arm from `watch-arm.sh`, as for a missing result below.
- **`result=ERROR reason=role`** — the watch asked the role resolver for the author's login (`as-role.sh --login author <repo>`) and was refused; the resolver's reason is on stderr. `operator-auth` is your own `gh` auth, when the author falls back; the others (`no-login`, `shared-identity`, …) are the author App's configuration. Fix that, then re-spawn.
- **`result=IDLE`** — the window elapsed with nothing. **At the review stage this means something is probably wrong** — a reviewer nobody started or that never replied, or the wrong `<num>`/`<repo>`. **With a reviewer you spawned**, go to `references/spawned-reviewer.md`, "Your review watch came back `IDLE`", after the `pr-verdict.sh` check below. Otherwise, wake once and tell the operator, ending, unless you are a dispatched agent, on the closing line in `<skill-dir>/../findings-review/references/report.md`, "The closing line": **Your move:** with what to check and, for when no reviewer is on the PR, the two ways to start one: saying "start the reviewer" here, which you do per `references/review-rounds.md` step 3 with `--starts=agent`, first arming the watch from this run's `── re-arm ──` line, or `review <PR URL>` in a **new** session. Where `reviewer-start.sh` read no reviewer bot, `reviewer-setup` comes first. Do **not** silently re-arm. (The reviewer role treats `IDLE` as routine, which is why the role is an argument rather than a caller convention.)

  **An `IDLE` carrying `window_left=` is not this.** In a session that limits background commands, a run also ends at a wall-clock ceiling, which a long suspend reaches with most of the window unspent. Re-arm from its line, and neither report it nor count it.

  **Check whether HEAD is already approved before reporting that no review landed** — run `pr-verdict.sh` per `references/approval.md`. If it is `APPROVED` at HEAD, the review is *in hand* and the watch simply missed it. Reporting "no review has landed" over a standing approval is a false statement about the PR, made from the watcher's blind spot rather than from the PR. If HEAD is not approved, the entry above stands.

- **`result=CHECKS checks='<names>'`** — a check on the watched head stopped passing. Read it before telling the reviewer a finding is addressed: a round spent on a red build you pushed is a round nobody needed. Re-arm from the printed line, which carries the failure as handled so a standing one does not wake you again. `failed_tests='<names>'` rides along when the job log names them in `not ok` lines. Without it, the report carries each failing job's log up to its `##[error]` line under `── failed log ── <job id>`; when neither came back, `gh api --allow-escape-sequences repos/<owner>/<repo>/actions/jobs/<job-id>/logs` reads the whole log, which `gh run view --log-failed` refuses while other jobs run.

  **A failure in a test the diff doesn't touch gets one rerun before anything else.** It touches the test when it changes the test, or anything the test loads or runs. Take the run id from the check's link in `gh pr checks <num> --repo <repo>`, run `gh run rerun <run-id> --failed --repo <repo>`, and wait on it with a background `gh run watch <run-id> --exit-status --repo <repo>`: the PR watch says nothing when a rerun passes, so its silence cannot tell you the outcome. A repeat failure can also wake the PR watch as `CHECKS`; that is the same event, not a second one, and gets no second rerun.
  - **The rerun passes**: it was a flake. Leave the PR as it is, and name the test and both attempts' URLs under Actionable in your next report.
  - **It fails again on the same head**: don't presume a flake, since the diff may have changed timing somewhere the test reaches. It is a finding. For every finding, the first question is whether it points towards a way the design can be improved: answer it per `<skill-dir>/../issue-workflow/references/design-check.md`, "Answering a finding", then fix it.
  - **It ended any other way**: `--exit-status` exits non-zero on any conclusion but `success`, so read `gh run view <run-id> --json conclusion --repo <repo>` before counting a second failure. `failure` and `timed_out` are one, since a hang is something the diff can cause. Any other conclusion, such as `cancelled` or `startup_failure`, says nothing about the test. If the PR's head has moved since, a failure on the new head is a new event with its own rerun; if not, rerun once more, and investigate if it ends the same way.
- **`result=DIRTY`** — a conflict with base. (A terminal block is not reported at this stage: while a review is running, a blocked PR is the ordinary state of a healthy one — one unresolved thread is enough where the repo requires them resolved. It reaches you as `merge=blocked` on the window's `IDLE`, and becomes a reportable stop only under `--merge-stage`, which `references/merge-wait.md` adds once the review is clean.) Surface the cause and ask; don't resolve a conflict autonomously, except for a stacked PR whose base moved, which `references/stacked-branch.md`'s "A stacked PR whose base moved" rebases at this stage too. It prints no re-arm line *on its own*: nothing about that state changes until a human acts, so a watch re-armed on it wakes on it again every tick. Once the cause is dealt with, arm from `watch-arm.sh`, as for a missing result below. When the same tick also held activity, it arrives as that burst carrying `merge=DIRTY` — handle the round, re-arm, and the bare stop follows on the next tick.

  A PR merely *waiting* for its first review is not this. That is also `BLOCKED` on GitHub, and the watch reports it as nothing at all — which is right, since waiting is what it was armed to do.

- **No `result=` line at all** — the task was killed or failed rather than returning. (A watch you stopped yourself, to run its line with `--now`, is not this: the `--now` run's result stands in for it.) This is the dangerous one, because it looks exactly like a quiet watch while being its opposite: the watcher stopped observing, and anything pushed or posted since is unreported. **Never treat a missing result as "nothing happened."** Build the next watch from GitHub rather than from what the watcher last told you:

  ```bash
  "<skill-dir>/../../scripts/watch-arm.sh" <owner>/<repo> <num> --role=author --round-dir=<draft directory>
  ```

  On `result=OK`, run the `── next ──` call it prints: the round since the PR went to review. Answer what in it is unanswered, per `references/review-received.md`; it repeats what you already handled. Then spawn the `── re-arm ──` line as printed, in the background with `timeout: 7200000`. At the merge stage, `references/merge-wait.md`'s "No re-arm line" adds `--merge-stage`. Traces make the loss diagnosable after the fact — see the trace note in `references/review-rounds.md`.
