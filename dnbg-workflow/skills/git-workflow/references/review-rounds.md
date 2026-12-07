# Git workflow: review rounds

Part of the `git-workflow` skill. Read this when the operator sends the PR to
review, before spawning anything. `SKILL.md` carries the flow up to that point;
`references/review-received.md` takes over when a review comes in.

## Watching for the first review

When the operator picks a "Send to review" option in `SKILL.md`'s picker, or otherwise signals the PR is ready (says "ready", "go", "mark it ready", etc.):

1. **Mark it ready.** Also run this on a PR already out of draft, where it marks nothing and prints the same line:

   ```bash
   "<skill-dir>/../../scripts/mark-ready.sh" <owner>/<repo> <num> --round-dir=<draft directory> [--retrospective]
   ```

   `--round-dir` is where the watch writes each round it fetches
   (`references/draft-files.md`). Add `--retrospective` when the session-start
   note says retrospectives are on and you may close out here: you are a
   dispatched implementer, or a main session that will hand off.

   - **`result=OK`**: the first watch call is under `── arm ──`.
   - **`result=ERROR` with `marked_ready=1`**: the PR is ready and a read after
     that failed. Run it again for the line.
   - **Any other `result=ERROR`**: this run did not mark it ready. Fix what
     `reason=` and stderr name, and run it again.

   Then, unless you are a shepherd, follow `SKILL.md`'s "Handing off at
   ready". Handing off, skip to step 3.
2. **Spawn the `── arm ──` line as printed**, however many turns later, as a **background** task (Bash `run_in_background: true`, `timeout: 7200000`), and every re-arm of it the same way. If compaction lost the line, arm from `watch-arm.sh`, per `references/watch-results.md`, "No `result=` line at all". Without the timeout a headless session stops the watch after 10 minutes, and it returns no result line. It blocks until something happens, so its idle polling never enters the conversation, and the harness wakes you when it returns. It ignores only the author role's login, so with an author App a comment from the operator's account wakes it.
3. **Start the reviewer, or say who does**, unless you are a dispatched agent,
   whose dispatcher starts it. `--starts` is the choice made at the picker,
   `agent` for option 1 and `operator` for option 2. Add `--handoff` when you
   hand the PR to a shepherd, and one `--pr` per sibling, in merge order: a PR
   that another sibling depends on comes first. You know the dependencies and
   the shepherd does not, so it merges in the order you give.

   ```bash
   "<skill-dir>/../../scripts/reviewer-start.sh" --pr=<PR URL> --starts=<agent|operator> [--handoff]
   ```

   At `spawn=yes`, dispatch the reviewer per `references/spawned-reviewer.md`,
   which also says how you handle its reports. Either way, end the turn on what
   the script printed after its first line, verbatim, as the closing line in
   `<skill-dir>/../findings-review/references/report.md`, "The closing line".
   When an earlier action is still the operator's, a `**Done:**` line's text
   goes under **Your move:** with it.

**Re-arm from the line the watch prints, not from the clock.** Every result you
re-arm from is preceded by a `── re-arm ──` line carrying the next invocation
with `since` set to that run's own `now`. Reading the clock instead skips
whatever landed between the run returning and the next one starting, and
activity is counted against `since`, so what falls in that gap is filtered out
for good rather than deferred.

Both watchers trace themselves to `${TMPDIR:-/tmp}/dnbg-watch/<script>-<pid>.log` by default. When a watch returns no result line, that trace says which of three things happened: a `SIGNAL=` line (something stopped it), an `EXIT code=` line (it stopped itself), or a `tick` line and nothing after (an uncatchable kill). It is the only record of why — a killed watch writes no result, and its task output holds at most the `alive` heartbeat lines a running watch prints every minute.

**Do not hand-roll this loop.** It filters your own activity out, settles before reporting so a burst arrives whole, and polls on the SHA you last handled rather than current HEAD — a hand-written version gets each of these wrong in ways that surface as a review silently lost or a stale one reported as fresh. `tests/watch-pr.bats` pins them.

**What each result means is in `references/watch-results.md`.** Read it on the
watch's first return of the session, before branching on what it said, and
again when a result is `ERROR`, when a watch returns no `result=` line, or when
the context has been compacted since. Each result there says whether to re-arm;
`## Re-arming` below says how.

## Re-arming

**A result line carrying `verdict_sha=<sha>` is the value to re-arm `--last-verdict` with.** It means the level-triggered check fired — a verdict stands at HEAD that you had not handled. No such field means it didn't fire, so carry the value you already had forward. Re-arming with an empty `--last-verdict=` after handling a verdict that is still at HEAD wakes the next watch instantly and repeatedly, since nothing about that verdict has changed.

The `verdict=<state>` beside it says which verdict that is, so you can tell a clean approval from a findings round before fetching anything. It is a branching hint only — the clean-review path in `references/review-received.md` re-reads the verdict rather than trusting it.

**Your own push needs no re-arm.** A running author watch takes your push without waking, so leave it running, and run the line it prints next as printed: it never needs a value edited in. That line's head is the last one a round covered, so the next round's diff includes your own commits. A watch that is no longer running is armed from `watch-arm.sh`, per `references/watch-results.md`.


