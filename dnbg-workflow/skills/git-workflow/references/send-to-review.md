# Git workflow: the send-to-review picker

Part of the `git-workflow` skill. Read this when `SKILL.md`'s "After opening a
draft PR" has announced the draft. `<skill-dir>` is the skill's Base directory.

In delegated mode, ask per `<skill-dir>/../issue-workflow/references/delegated.md`. A dispatched agent asks only "Send to review" or "Not yet", and skips the rest of this file: its dispatcher starts the reviewer.

In a main session, read two things first, and again when the operator says "ready" later. Pass one `--pr` per sibling PR, in merge order (`references/multi-repo.md`), and one `--issue` per issue the work resolves:

```bash
"<skill-dir>/../../scripts/reviewer-start.sh" --pr=<PR URL> [--issue=<issue URL>]
"<skill-dir>/../../scripts/context-size.sh"
```

The second decides whether you will hand off, per `SKILL.md`'s "Handing off at ready". At `reviewer=ready`, ask the operator with a picker with three options:

1. **"Send to review, and start the reviewer (Recommended)"**: "I mark the PR ready, start a reviewer subagent, and answer its rounds. You can't talk to the reviewer directly. To always start the reviewer this way, turn on `auto_start_pr_reviewer` with `/dnbg-workflow:setup`."
2. **"Send to review, you start the reviewer"**: "I mark the PR ready and give you the prompt that starts a reviewer in a new session."
3. **"Not yet"**: "The PR stays in draft. Say 'ready' when you want it reviewed."

What changes them:

- **You will hand off**: option 1 is **"Send to review, and hand off (Recommended)"**: "I mark the PR ready and give you one prompt to paste into a fresh session. The fresh session starts the reviewer and answers its rounds.", followed by option 1's sentence about the setting.
- **The session-start context says sending a PR to review starts its reviewer** (`auto_start_pr_reviewer`): two options, **"Send to review (Recommended)"**, with option 1's description for your case minus the sentence about the setting, and "Not yet". Sending takes option 1.
- **`assigned=` is a URL or `unknown`**: a reviewer may already be waiting on the issue. Ask with all three options, even with the setting on or after a plain "ready", and recommend option 2 instead of 1. The question links the comment, or says the issue's comments could not be read.
- **`reviewer=` is anything but `ready`**, or the script failed: two options, "Send to review (Recommended)", "I mark the PR ready and tell you what the reviewer still needs.", and "Not yet". Sending takes option 2.

What the operator has already said in this session about who starts the reviewer, that they will or that one is already on the PR included, wins over the setting and over `assigned=`. With the reviewer `ready`, a plain "ready" or "go", given in advance or later, takes option 1 unless they said so or `assigned=` has you ask.

On either "Send to review", run the flow in `references/review-rounds.md`, which sends you to `references/spawned-reviewer.md` when you start the reviewer. On "Not yet", leave the PR in draft and carry on — the operator saying "ready" later re-enters the same flow.

Don't offer "or run `gh pr ready` yourself" as an option. The watch and the review handling only fire when you run the mark-ready step, so an operator who does it out-of-band gets no follow-up from you and has been told otherwise.
