# Issue workflow: picking one up

Part of the `issue-workflow` skill. Read this once the issue is claimed
(`references/claiming.md`), before writing any code; `SKILL.md` carries the
host check and the reference conventions, and `references/creating.md` covers
writing an issue body.

## Picking up an issue

When resolving an issue, the body is the contract — once the freshness probe below passes, trust the creator's labeling and don't re-research what's already inline. Trusting the inline research is not the same as accepting the issue's conclusions: the body still gets a critical review (below) before any code, the way code gets one before it merges.

### Working the issue

- **Read the issue body first.** It often contains enough context inline; links are usually supplementary, not load-bearing.
- **Orient on the thread from its digest, never by reading every comment.** `"<skill-dir>/../../scripts/issue-digest.sh" <owner>/<repo> <n>` prints a line per decision row, open delegated question, latest review verdict, and comment it does not classify, each with its URL, and the operator's comments newer than the last row as bare URLs. Read each operator comment, and any other comment only when its line bears on the work, by URL: `gh api repos/<owner>/<repo>/issues/comments/<id> --jq .body`, `<id>` being the number after `issuecomment-`.
- **Run a cheap freshness probe before implementing.** Bodies rot: work partially ships, referenced mechanisms get superseded. Mechanically check the body's anchors — do the named files/functions exist in the current tree; are referenced PRs in the state the body implies (`gh pr view --json state`)? This is existence/state checking, not re-research — don't read content beyond what the probe needs. If the body contradicts the tree, surface the contradiction instead of proceeding (without `AskUserQuestion`: `references/delegated.md`): the issue may be half-shipped, and faithfully implementing it duplicates landed work.
- **Follow a link only if BOTH are true:**
  1. The current context doesn't answer a specific question you need to proceed (e.g. "what schema does the new column have?", not "what's the general background?").
  2. The link is in "Required reading", or is explicitly called out as holding the answer.
- **Hard recursion cap at depth 1.** If a followed link contains another link, stop. If a second hop seems genuinely necessary, ask the operator the specific question instead (without `AskUserQuestion`: `references/delegated.md`) — a human can answer it or point at the one piece of context that matters, cheaper than transitively reading three more linked PRs.
- **Prefer one targeted fetch over many.** Need one file from a linked PR? Fetch it directly (`gh api /repos/.../contents/<path>`) rather than reading the whole PR.

Anti-patterns:

- Reading every PR in a "Related (optional)" section.
- Reading a linked PR's full diff when only its description is relevant.
- Following links transitively (issue → PR → design doc → discussion) when the original issue already has enough context.

If unsure whether a link is critical, lean toward NOT following — ask the operator if the gap actually blocks progress (without `AskUserQuestion`: `references/delegated.md`).

### Review the issue critically before implementing it

An issue is written by a fallible author, the same as code — and it earns the same scrutiny: a review pass *before* any code is written, not deference. The freshness probe above asks "is the body still true to the tree?"; this asks the prior question, "was the body ever right?" The two are independent — an issue can be perfectly current and still misdiagnosed.

This pass is mandatory and applies to **every** issue, including a fully-researched one with a verified "Proposed approach" — a confident, well-anchored body can still be confidently wrong, and a clean freshness probe is no substitute for it. It is not a rubber stamp: "passes review" is a conclusion you reached by actually probing the body, not the default you fall to when nothing jumps out. Probe for:

- **Misidentified problem** — the reported symptom is real but the stated cause is wrong.
- **Symptom, not root cause** — the proposed fix papers over a downstream effect; the real defect is upstream and will resurface. When the issue reports a bug, it is a finding. For every finding, the first question is whether it points towards a way the design can be improved: answer it per `references/design-check.md`, "Answering a finding".
- **Wrong approach** — the problem is real and correctly diagnosed, but the proposed direction is costlier, less safe, or less aligned with the code than an alternative. Answer `references/design-check.md` for the approach to find out.
- **False premise** — the issue assumes a behavior, constraint, or code structure that doesn't actually hold. Verify the load-bearing *assumptions* against the tree, not just the anchors: that anchors exist is the freshness probe's job; whether the claim *about* them holds is this one's.

The output is a position: the issue is sound and you'll implement it, or it has a problem you can name. When you find a problem, surface it to the operator — don't silently re-route (the operator may know something the body doesn't, and the divergence is itself a design decision; see below) and don't faithfully implement what you believe is wrong. Without `AskUserQuestion`, raise it per `references/delegated.md`.

### Match your handling to how grounded the issue is

Issues arrive at two depths, and what the resolver owes differs by depth:

- **Grounded** — the research is done and the approach is articulated against real code (a verified "Proposed approach"). Once the critical review above passes, implement that approach; don't treat a settled direction as one option among many or redesign it for taste.
- **Under-researched** — the issue names a real problem or goal, perhaps with implementation hints, but no code-grounded proposal. Here *you* are doing the design the creator didn't: investigating the code, weighing options, and forming the approach. That approach is a new decision, not a restatement of the issue, so answer `references/design-check.md` for it before proposing it.

**When you do the design, get buy-in before implementing it.** Make the operator aware of the situation — which depth the issue is, what the critical review found, and the approach you propose — and get approval before writing code. The same gate fires when the critical review re-routes a grounded issue: diverging from the stated direction is a design decision the creator never made, so it needs sign-off. Frame the ask as a recommendation with the alternatives and your reasoning, not an open question. Without `AskUserQuestion`, that ask, with any critical-review concern, is the question in `references/delegated.md`: post it and stop before writing code, as the already-claimed and failed-freshness-probe cases do.

A grounded issue that passes the critical review cleanly needs no separate approval step — the creator already made the design decision and the review is the check on it. The approval gate is for design *you* introduce, not a checkpoint on every pickup. But "no separate approval" is not license to rush to "grounded, proceed" by skimping the review — the gate is cheap because the review was real, not because it was skipped.

### When to run the criteria met by a run

A criterion met by a run (an eval, a live exercise) is run before the PR leaves draft, unless the next paragraph lets it wait, and recorded on it: the output, the commit it ran on, and the invalidating paths and proven behavior the criterion names (`references/creating.md`). A later commit outside those paths leaves the run standing; one inside them that changes what the run proves means running it again, whether it lands on your branch or on the PR's base branch. `git diff --name-only <run commit> $(git merge-tree --write-tree origin/<base-branch> HEAD) -- <paths>` lists both, comparing the run's tree with the tree your PR will land, the comparison the reviewer makes; recompute it whenever either branch moves. For each file it lists that you judge leaves the behavior as it was, add to the record the file, what changed in it, and why that does not alter what the run proves, whenever the commit lands, review-round fixes included; a changed file the record does not cover counts as voiding the run. Where the criterion names paths alone, every change under them means running it again. When the run needs the operator, such as a merge in a test repository or a session only they can start, ask for that part as soon as the branch can be run, in one message, rather than at send-to-review. A run you cannot make yourself, such as one only a main session can make when you are a subagent, is a question to whoever dispatched you, not a criterion to skip.

When the run's invalidating paths overlap the skill text the diff changes, a review fix is likely to void it, so the run may wait until after the first review round with no blocking finding. Record the criterion in the PR description as `pending (deferred until after the first clean round)`, with that reason, and send the PR to review without the run. The run is due as soon as that round's verdict is in, and its asks go out then rather than earlier: make it, asking for any operator part, or, for a run only a main session can make, ask whoever dispatched you for it. Post its record as a PR comment, which wakes the reviewer's watch where a description edit does not, and in the same step replace the pending line in the PR description with a link to that comment. The merge handoff waits until the reviewer has re-verdicted on that record.

### Surface design changes that emerge mid-implementation

The buy-in gates above fire *before* code — at pickup, on an under-researched issue, or when the critical review re-routes a grounded one. But design decisions also surface *during* implementation: you start building the agreed approach, then hit a wall, find a better path, or discover a contract has to change, and you course-correct. That mid-flight change had no gate — the operator signed off on the issue's design (or the one agreed at pickup), not this one. Left unsurfaced, it's discovered at review or manual-test time, after the change and any rework are already paid for and after review ran against a design no one approved — the latency this rule exists to remove.

This applies to any PR. Without an issue, the agreed design is whatever you
and the operator settled on in chat.

A **substantive** design change is one that departs from the issue's described approach, alters an external contract or interface, or otherwise changes what a reviewer or manual tester would evaluate. Routine implementation choices are not this; don't announce every decision. The litmus: *would the operator be surprised to learn this at review time?* Answer `references/design-check.md` for the design as changed.

Where the issue spells out an interface (the calls, flags, variables, exit codes or outputs its callers see) or says which side computes a value, these changes to it are departures whatever the litmus suggests:

- **Adding to it**, such as a fourth call where the issue fixed three, or an exit code it did not list.
- **Removing from it**, such as dropping a flag the issue listed.
- **Moving where a value is computed**, such as deriving inside a script a value the issue had its callers pass as a flag.

**Surface a substantive change clearly in chat before you move the PR out of draft** — state what changed from the agreed/issue design and why. The draft→ready transition (the `git-workflow` send-to-review picker) is the gate: it's the moment the operator's attention, the reviewer's, and manual testing all turn to the work, so the notification must come *before* that ask, not be folded silently into the send-to-review step. Recording it in the PR body too (per `git-workflow`'s "surface gaps" rule) is necessary but not sufficient — the PR body is read at review time, which is exactly the latency being removed; the chat notification before send-to-review is what's additional. Without `AskUserQuestion`, the change is a question rather than a report: before building it, post it as a `Delegated question:` per `references/delegated.md`, with the design as it stands as one option and the change as another, and end the turn on it. One recognised only after it is built is still that question, posted on its own with the built state as one of its options; it never joins the send-to-review question or stays a note in the PR description.

**A substantive change that a PR review asks for goes to the operator before it is built**, even when they chose to have review rounds handled automatically, and an "auto-handle the review" given in advance does not answer it. Ask with `AskUserQuestion`, with the agreed design as one option and the reviewer's as the other, in the same call as the findings picker when that fires. Without the tool, it is the `Delegated question:` above. When the agreed design stands, record that in the issue's body, or in the PR description when there is no issue, and decline the finding on the operator's instruction, in its thread or, when it has none, in a PR comment @-mentioning the reviewer.
