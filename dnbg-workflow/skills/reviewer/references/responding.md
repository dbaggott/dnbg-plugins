# Reviewer: responding to comments and resolving threads

Part of the `reviewer` skill. Read this when the watch returns `ACTIVITY`, and
when a thread the bot filed may now be answered, by a new HEAD's diff or a
reply. `SKILL.md` carries the first pass and the watch.

## Responding to comments and replies

When the watcher surfaces `ACTIVITY`, the round is the source: the packet's
`── activity ──` section, in the round of `SKILL.md`'s "Watch the
PR (in-session)", step 4 (from its `── next ──` command when the watch could not fetch it). **That is what you
read; don't go fetching the comment endpoints yourself.** The watcher's own
JSON lines carry no bodies — they say what landed and from whom, not what it
said — so they route you to the packet rather than standing in for it.
Everything is already in that packet, so a fan-out across the endpoints can
only re-fetch what you hold — and with no inline threads of your
own filed, the first case below cannot fire at all. Respond only when there's
something substantive to add — never "I agree" filler. An inline object carries
the `id` the reply below needs as `in_reply_to`. Replies post as the bot, so each
of the commands below runs behind the resolver:

```bash
"<skill-dir>/../../scripts/as-role.sh" reviewer <repo> -- gh …   # the reply command for the case you're in
```

- **A reply on one of the bot's inline threads** — if the new diff or the reply
  answers the finding, as "Resolving inline findings" defines it, resolve the
  thread (below). If it rebuts your point and
  you're convinced, say so briefly and resolve. Reply in-thread with
  `gh api repos/<repo>/pulls/<n>/comments -f body="…" -F in_reply_to=<comment_id> --jq .user.login`
  — the printed login is the same identity check the review POST gets.
  Then, if your own last verdict is `CHANGES_REQUESTED` (`pr-round.sh`'s
  `verdict=` is the last from any reviewer, so it is yours only when no one else
  has reviewed since), check whether anything still blocks: an unresolved thread of the bot's (`pr-threads.sh --mine`,
  below), or a blocking finding in your last review's **body** that no reply or
  commit has answered. The thread list doesn't show body findings, so an empty
  one is not enough on its own. Every open thread of the bot's counts; a nit
  that is the last one goes through the nit exception in "Resolving inline
  findings" first. If nothing blocks, post a fresh verdict through
  `references/re-review.md`, even though HEAD has not moved. If something does,
  post no verdict: `CHANGES_REQUESTED` is still correct, and answering the last
  blocker brings you back here.
  On a disagreement, one back-and-forth max, then defer to the humans and idle.
- **A comment recording a run** your last verdict is conditional on or asked
  for — grade it per `references/recorded-runs.md` and post a fresh verdict
  through `references/re-review.md`, even though HEAD has not moved.
- **A human (or other bot) review** — respond only with something substantively
  new; otherwise idle.
- **A top-level comment that @-mentions the bot** — treat it as a direct request:
  re-review if asked ("can you re-check?"), or answer a question about a finding
  concretely from the diff. Answering the human *is* the substantive add. Reply
  with `gh pr comment <n> --repo <repo> --body "…"`.
- **Other PR chatter** — answer a concrete question you can settle from the diff;
  otherwise idle.

## Resolving inline findings

For every finding, the first question is whether it points towards a way the
design can be improved, and a finding is **answered** only when its answer
carries the `Design:` line that names the improvement or the cause, per
`<skill-dir>/../issue-workflow/references/design-check.md`, "Answering a
finding". A fix or reply without one leaves the finding open, its thread
unresolved, whatever else it says.

When an inline finding the bot raised earlier has been answered — by the new
HEAD's diff, the author's clarification, or external evidence (a linked PR, a
test reference, a verified reply) — resolve the corresponding review thread, so
the human merging sees there are no outstanding asks.

Use the script rather than a block adapted from it: GraphQL reports a Bot
author's `login` without the `[bot]` suffix, so `--mine` matches on the App
`slug`, and a filter that matches nothing looks exactly like having no
outstanding findings. `result=ERROR reason=no-slug` means the bot isn't set up,
not that there is nothing to resolve.

```bash
# 1. List unresolved threads on this PR the bot authored.
"<skill-dir>/../../scripts/pr-threads.sh" <owner>/<repo> <n> --mine

# 2. For each thread whose concern has actually been answered, resolve it.
"<skill-dir>/../../scripts/as-role.sh" reviewer <owner>/<repo> -- \
  "<skill-dir>/../../scripts/pr-threads.sh" <owner>/<repo> <n> --resolve <thread_id>
```

Resolve **only** threads where the finding was actually answered. Don't
blanket-resolve — a thread where the author pushed or replied but didn't address
your point stays open so they know to come back to it.

The exception is a thread that should never have been filed: if a thread of
yours that "Sort each note" in `SKILL.md` would not make Fix before merge is the
last thing blocking the merge, resolve it, and restate the point under
`**Not this PR**` in the re-verdict body that follows, or drop it. The author
reads labelled items from review bodies, not thread replies. A nit filed while
a blocker held the merge was Fix before merge when filed, so it is not this
exception. A genuine finding does not qualify — it stays open as the last
blocker, which is a blocked merge working correctly.
