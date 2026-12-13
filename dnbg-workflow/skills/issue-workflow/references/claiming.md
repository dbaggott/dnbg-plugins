# Issue workflow: claiming one

Part of the `issue-workflow` skill. Read this first when picking up an issue,
before touching any file or opening a worktree; `references/resolving.md`
carries the work once the claim is yours. `SKILL.md` carries the host check
and the reference conventions.

## Claim it first — and check it isn't already claimed

An issue being worked must look in-progress from the outside, or the next session (or agent, or human) picks it up in parallel. Both halves apply at pickup time, before any implementation:

**1. Check for an existing claim.** Two calls, because the human signal and the PR signal come from different places:

```bash
# Assignee, labels, whose claim it is, and the operator's login.
"<skill-dir>/../../scripts/claim-issue.sh" <owner>/<repo> <n> --as=author

# Every PR that might already be resolving it — closing references, timeline
# cross-references, and text search, unioned and deduped.
"<skill-dir>/../../scripts/pr-sources.sh" <owner>/<repo> <n>
```

`<skill-dir>` is this skill's announced Base directory. The path reaches out of it because the script is shared with `git-workflow` and `reviewer`, which ask the same question from the other side; `CLAUDE_PLUGIN_ROOT` is exported to *hook* processes rather than to yours, so a skill can only address a sibling relative to its own base — and skill directories are always `<plugin>/skills/<name>/`, which makes `../../scripts/` deterministic.

**The PR check is not belt-and-braces, and it must not be narrowed to closing references.** Those list only PRs carrying a closing keyword, and `<skill-dir>/../git-workflow/references/multi-repo.md` has **exactly one** sibling close the issue while the rest merely reference it. Check the keyword source alone and an in-flight multi-repo change reads as unclaimed the moment its closer merges — so a second session starts work already half-shipped. `reviewer`'s issue-scoped wait asks the same question and goes through the same union, so neither side maintains a copy of it.

⚠️ **A `count=0` with a failed source is not "unclaimed".** `pr-sources.sh` answers with whatever survived and names any source that didn't, so read those fields before concluding nothing is in flight — starting work over someone else's in-flight PR is exactly what this check exists to prevent. Treat `result=ERROR reason=all-sources` the same way: it means the check could not see.

The issue is already in progress if `claim-issue.sh` reports anything but `UNCLAIMED` (an assignee is set, or **any** `assigned:*` label is present), or `pr-sources.sh` lists a PR reading `state=OPEN`, or `state=unknown`, which it could not read and may be open (note a URL may be in a different repo than `<repo>`, which is why they are URLs rather than numbers). If so, don't start — surface what you found (which signal, which PR, how old the claim comment is, which is the script's `at=`) and ask the operator (in delegated mode: `references/delegated.md`). An open issue with an `assigned:*` label but **no** open linked PR and an old claim comment is the stale-claim signature — the claiming session probably died without finishing. Say so when asking, but proceeding past someone's claim is the operator's call, never yours.

The `assigned:*` namespace is deliberately open: whatever else works these repos — another agent, a bot, a teammate's tooling — claims with its own label in that namespace, and the check above matches the prefix rather than an enumerated list, so a new claimant needs no change here.

One case needs a second look: a claim of the operator as assignee + `assigned:agent-session` — or a legacy `assigned:claude-code`, which claims made before the rename still carry, since nothing removes an old claim's marks — may be this very session's earlier mark, or a sibling session run by the same operator. The assignee can't tell them apart, since every claim assigns the operator, whichever role posted it. The **session id in the claim comment** does, and `claim-issue.sh` compares it: `result=OWN`, `FOREIGN` or `UNCLAIMED`, with the claim's id (`claim=none` when it carries none) and its comment's time.

It tests the **latest** claim comment, not any of them. An issue can carry more than one claim (a sibling claimed, the operator waved you past it, and now you are back), and matching against the whole set means finding your own older id and proceeding straight past a sibling who is working the issue right now. The most recent claim is the one that is live.

- **`OWN`: the id matches this session's claim id** — this session's own mark, or its dispatcher's, and still the standing one. Proceed; note it in one line. A resumed session keeps its id, so re-reading your own claim after resuming matches rather than looking like a stranger's.
- **`FOREIGN` reading `handed_over=1`, when you are a shepherd taking that issue's PR to merge** (the `shepherd` skill, whose `shepherd-start.sh` normally claims it) — the implementer handed the claim to you across the handoff to a fresh session, which changes the session id. Claim it under step 2 without asking, and without `pr-sources.sh` or the project check: the open PR it would list is the one you are taking.
- **`FOREIGN` with an id** — a sibling session, which is a real claim by another worker. Stop and ask, exactly as for any other claimant (in delegated mode: `references/delegated.md`).
- **`FOREIGN claim=none`, held only by the operator (`assignees=` names no one but the line's `operator=` login, and `labels=` only your claim label or `assigned:claude-code`)** — the claim predates this scheme, came from a harness that exports no session id, or the label was applied by hand with no claim comment behind it. Unless in delegated mode, note the claim in one line and proceed; in delegated mode, stop and ask per `references/delegated.md`.
- **`FOREIGN claim=none` with any other holder** — a teammate assigned by hand, or another tool's `assigned:*` label. A real claim: stop and ask, as for a sibling.

One quirk worth knowing rather than guarding against: a delegated session surfaces an existing claim *as a comment*, so a claim quoted verbatim at line-start can itself become the latest claim line. The id inside a quotation is the sibling's, not yours, so the comparison still lands on stop-and-ask — the benign direction.

The test is deliberately one-directional — only an exact id match licenses proceeding — so every id it can't positively account for lands on stop-and-ask, the safe side. That is what lets a delegated session, which has no one to ask, proceed past its own claim.

The same check guards the dispatch direction: before routing an issue to anyone else — assigning a person, applying another agent's `assigned:*` label — run it and surface any existing claim before applying the new one (in delegated mode: `references/delegated.md`).

**Then, unless the claim read `OWN`, check the issue's project** per
`references/project-pickup.md` before claiming: a child of a project, or a
tracking issue, gets one question first.

**2. Claim it.** Three marks, each serving a different reader:

```bash
"<skill-dir>/../../scripts/claim-issue.sh" <owner>/<repo> <n> --claim --as=author \
  [--label=<label>] [--stamp=<version>]
```

It creates the label when the repo lacks it, assigns the operator, and posts `Claimed by an agent session (<id>).`, where `<id>` is this session's claim id, which a dispatched agent shares with the session that dispatched it. The label and the comment go up as the author role: its App, or the operator's own account when the author has none. `result=OK` carries the comment's URL and `as=<login>`, plus `fallback=unconfigured` when it ran as the operator; `result=ERROR reason=claim-write` means a mark may be missing, so check the issue before proceeding, and `reason=role` means the resolver refused and wrote nothing, with why on stderr.

- The **assignee** makes the claim visible in issue lists and on the issue page.
- The **label** disambiguates what the assignee can't: every claim assigns the operator, since an App can't be an assignee, so assignee-alone could mean "the operator will get to this someday". `assigned:agent-session` means an agent session took it. The name stays agent-agnostic on purpose — it matches what the mark actually communicates, and keeps the mark this plugin applies inside the open `assigned:*` namespace described above rather than carving out a vendor-specific corner of it. Creating it on demand makes the claim work first-try in any repo.
- The **stamp**, `--stamp=<version>`, goes on only **if a `## dnbg-workflow <version>` note appeared at session start**, with the version it names, and lands on its own line under the claim. With no note, leave it off, taking the version from nowhere else.
- The **comment** timestamps the claim — GitHub's own comment timestamp, no date in the body needed — and names the claiming session. The timestamp is what makes staleness detectable; the id is what makes the own-claim test above mechanical instead of a judgement call. Where no session id is exported the comment says `(id unavailable)` rather than posting an empty pair of parentheses that reads like a match failure.

**`assigned:agent-session` is the default, not a constant.** The label name is configurable, so if a `dnbg-workflow` note at session start names a different one, that note wins and `--label` passes *that* label. With no such note, the literal above is what this session uses. What does **not** change either way is the check for someone else's claim: it matches the whole `assigned:*` prefix, never a single name, so it keeps seeing claims made under any label in the namespace — including the one this session would apply, the one a differently-configured session applies, and the legacy `assigned:claude-code`.

Nothing releases a claim except a decomposition, which releases its claim on the parent when its set review ends (`references/decomposing.md`, step 6); `claim-issue.sh` reads a claim followed by a `Released by` comment carrying its id as no claim. Once a linked draft PR exists it supersedes the claim as the in-progress signal, and when the issue closes, closed is closed regardless of labels. A lingering `assigned:*` label on an open issue is informative, not litter — it is exactly what makes the stale-claim signature above detectable.
