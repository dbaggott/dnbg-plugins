# Git workflow: a reviewer you spawned

Part of the `git-workflow` skill. Read this before your own session dispatches
a reviewer subagent: on a PR, as its author or its shepherd, or on an issue
body, from `issue-workflow`'s `references/spec-review-rounds.md`. A dispatched
author or shepherd spawns none: its dispatcher does.

`<skill-dir>` is the Base directory of the skill that sent you here.

## On a PR or an issue body

**Dispatch it** as `dnbg-workflow:reviewer-orchestrated`, in the background,
with the prompt its flow gives and nothing else but its draft directory line
(`<skill-dir>/../git-workflow/references/draft-files.md`): the reviewer judges
what is on GitHub, not this session's view of it.

Each turn it ends reaches you as a report. Whatever the flow, these are handled
the same way:

- **A `Delegated question:` it posted, or a failure to start**, such as no
  `reviewer-setup`: give it to the operator, and send the answer back with
  `SendMessage`.
- **It died on an error**: continue it with `SendMessage`, or dispatch a
  replacement when it can't be reached. A replacement picks up from GitHub.
- **Its close-out**: collect it for your own close-out's report, per
  `<skill-dir>/../process-review/references/retrospective.md`'s "Asking
  the agents for one", or, with retrospectives off, "When a retrospective is
  written".

Everything below is for a PR.

## Dispatching on a PR

One reviewer per PR, siblings included, after that PR's watch is armed per
`references/review-rounds.md`. Create its draft directory and print its prompt
in one command:

```bash
D=$(mktemp -d <scratchpad>/reviewer-<num>.XXXXXX) &&
  "<skill-dir>/../../scripts/dispatch-prompt.sh" reviewer --pr='<PR URL>' --draft-dir="$D"
```

Send everything after its `result=OK` line verbatim. Keep the agent's id and
your watch's task id.

## Its report that a review is posted

The report usually beats your watch, which is still settling. If you have
already handled that review, ignore the report. If the watch has already
returned, use its result. Otherwise:

1. Stop the watch with the harness's task-stop tool, by its task id.
2. Run the command that watch was armed with again, in the foreground, with the
   same arguments and `--now` added. It reads once, without settling.
3. Handle its result per `references/watch-results.md`, as if the background
   watch had returned it: that path says when its `── re-arm ──` line is
   spawned, and a clean review edits the line for the merge wait. An `IDLE` here
   means GitHub does not show the review yet, and the re-armed watch will catch
   it.

## When the round is ready for it

Once you have pushed and posted your replies, or posted anything else it has to
answer, such as a deferred run's record, tell it with `SendMessage`, giving the
head SHA and nothing else: `Round ready at <sha>.` What you have to say about a
finding goes in its thread.

## Its other reports on a PR

- **A question it posted on the PR** also wakes your watch. Handle whichever
  wake comes first and ignore the other, and never answer the comment as review
  feedback.
- **`**Reviewer handoff: APPROVED at <sha>**`**: pass it on beneath your merge
  handoff's report, above the closing line. The merge handoff does not wait for
  it. One that arrives before you have a merge handoff to give, as while you fix
  an Author's call item, make a deferred run or wait on a sibling, is held for
  it, and several are passed on oldest first. One that arrives after goes to the
  operator on its own, ending on the same `**Your move:**` line as the merge
  handoff (`<skill-dir>/../findings-review/references/report.md`, "The closing
  line").
- **Its close-out**: your final report waits for it, and the post-merge cleanup
  does not. After the cleanup, or on a close without a merge, if it has not
  arrived, send `<PR URL> is closed.`, and end the turn saying you are waiting
  for it. When it can't be reached, or ends that turn without a close-out, start
  no replacement: give the final report without it, and say so.
- **Anything else**: one short line, and no tool call.

## Your review watch came back `IDLE`

Only a background watch whose window ran out brings you here, so one without
`act=rearm`, after `references/watch-results.md`'s `pr-verdict.sh` check. A
healthy reviewer is between turns for most of a review, so a past report doesn't
show that it is still watching. Read whether its turn is in progress from the
harness's agent list, where it has one. Take the first case that fits, and
re-arm from the printed `── re-arm ──` line unless it says not to:

1. **Its turn is in progress**: just re-arm.
2. **It is waiting on an answer to its question**: re-arm, and remind the
   operator of the question.
3. **You owe the fix**, with no push or reply after the latest review: re-arm,
   and carry on with the fix.
4. **The PR is waiting on it**, with no review posted yet or your last push or
   reply unanswered:
   - **The first `IDLE` like this**: continue it with `SendMessage`: "If no
     watch of yours is running on <PR URL>, re-arm from `watch-arm.sh`, or
     review the PR if that answers `result=NONE`. If you are waiting on someone,
     say on whom."
   - **It can't be reached, or this is the next `IDLE` and nothing was posted
     since you continued it**: stop it, dispatch a replacement, and tell the
     operator.
   - **The replacement also went an `IDLE` with nothing posted**: report to the
     operator as `references/watch-results.md` says, and don't re-arm.
