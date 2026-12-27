# Issue workflow: filing an issue

Part of the `issue-workflow` skill. Read this when the body is written per
`references/creating.md` and labeled per `references/labeling.md`; `SKILL.md`
carries the host check and "Writing as the author".

## File it

**Show the Overview first.** When the operator asks the main session for an
issue, show its Overview in chat, then ask the operator with a picker: "File this
issue?"

1. **"File it (Recommended)"**: "I file the issue with this Overview and the
   full spec beneath it."
2. **"Change it"**: "Tell me what is wrong with the design. I correct it and
   show you the Overview again."

File only on approval. A correction changes the spec as well as the Overview.

Don't ask when:

- the operator has already approved the Overview or the full draft, as in
  `findings-review` and `process-review`;
- the operator said to file without asking, which "no review" alone does not:
  it answers the spec review's question below;
- the flow files without a question by its own rules, such as the children of
  an accepted design;
- you are in delegated mode: file it, and put the Overview in your report.

File it as the author (`SKILL.md`, "Writing as the author"), with the body
drafted in your draft directory
(`<skill-dir>/../git-workflow/references/draft-files.md`), and `<skill-dir>`
this skill's Base directory. This script is the only way an issue is filed: it
runs `gh issue create` under the role's credential, and a bare
`gh issue create` against a covered repo is blocked.

```bash
"<skill-dir>/../../scripts/file-issue.sh" <role> <owner>/<repo> \
  --title "<title>" --body-file <file> --label <label> [--label <label>…]
```

`<role>` is `author`, except for a closeout issue an orchestrator files, which
it files as `orchestrator` (`references/decomposing.md`).

An update to an existing issue is the body edit in "Writing as the author".

When a new or updated body came from a summary file and `dnbg-agent-summaries`
is installed, load its `summary-review` skill and set that summary's status as
its `references/summary.md` says for a summary an issue was filed from, in the
same turn.

## Filed as the operator

In a repo the session-start context says is filed under the operator's own
login (`issues_as_operator`), the project's automation acts on what its owner
opens, so filing an issue there can start the work at once. For those repos,
and whatever the sections around this one say:

- **Show the whole title and body, not only the Overview, and file only what
  the operator approved in that form.** None of the "Don't ask when" cases
  applies, except that they already approved this exact text. In delegated mode,
  or as a dispatched agent, don't file: put the draft in your report.
- **Write the body as the project's own instructions for its issues say**, such
  as a skill it ships for handing work to its automation, where it has any.
- **Take "Not now" on the spec review without asking**, since the work may start
  before a review ends.

The command is the one above, with the role `author`: the script picks the
login. Its stderr line is `file-issue.sh: result=OK as=<login>`. Every other
write on the issue stays the author role's.

## Offer the spec review

Once an issue filed on its own is created, read whether a reviewer is set up,
per `references/spec-review-rounds.md`, "Is a reviewer set up?". On
`result=OK`, ask the operator with a picker: "Spec-review <URL> now?", `<URL>` being
the issue's.

1. **"Spec-review it now (Recommended)"**: "A reviewer subagent reviews the
   issue from GitHub, and this session answers its rounds as the author. To
   always run spec reviews without this question, turn on
   `auto_run_spec_reviews` with `/dnbg-workflow:setup`."
2. **"Not now"**: "Nothing more happens here. Paste `review <URL> as a spec`
   into a new session when you want the review."

On "Spec-review it now", go straight to `references/spec-review-rounds.md`,
"Spawn the reviewer", without its "Who runs the spec review?" picker, and answer
each round per its "Answering". On "Not now", end with the prompt
`review <URL> as a spec` and nothing else.

The offer is not made for a child filed under `references/decomposing.md`,
whose set goes to review at its step 6; for a tracking issue, which "Is this one
issue or a project?" in `references/creating.md` already hands over; for an
issue filed by `findings-review`, `process-review` or `orchestrate`'s close-out,
which offer the batch form below instead; or for a gap reported upstream, below.

**When the session-start context says spec reviews run without asking**
(`auto_run_spec_reviews`), then where the offer above would be made, on the
read's `result=OK`, make no offer, in delegated mode or not: take
"Spec-review it now", saying in one line that the option is why. The
exception is an instruction the operator gave in this session not to review the
filing it names, such as "file it, no review" or "I'll review it later", which
takes "Not now". A standing preference read from earlier filings or a memory
file is not one, and neither is "file these quickly".

Otherwise, in delegated mode, take "Not now": put the line
`Filed, spec review not run: <URL>` in your report, on a line of its own,
followed by the prompt. That line is how an `orchestrate` run above you finds
the filing and makes this offer itself ("Wait on subagent reports"). This is
the default, not a question to post per `references/delegated.md`.

### With no reviewer set up

On `result=ERROR reason=not-configured`, ask in place of the offer: "No reviewer
bot is set up, so <URL> cannot be spec-reviewed yet. Set it up now?"

1. **"Set up the reviewer bot"**: "Create the reviewer's GitHub App with
   `reviewer-setup`, then decide on the spec review."
2. **"Not now"**: "Nothing more happens here. Once `reviewer-setup` has run,
   paste `review <URL> as a spec` into a new session when you want the review."

On "Set up the reviewer bot", load `reviewer-setup`, then run the read again:
on `result=OK`, make the offer above, and on anything else take "Not now". On
"Not now", end with the prompt `review <URL> as a spec` and one sentence saying
it needs `reviewer-setup` first. In delegated mode, take "Not now" and
say in the report that no reviewer is set up.

On any other `result=ERROR`, make no offer: go on as "Not now" does, with its
`reason=` and the line printed under it in place of the sentence about
`reviewer-setup`.

### Offer the spec review for a batch

A flow that files issues in one pass, one or more, asks once for all it decided
to offer, in place of the question above. The prompt is
`Review <URL>, <URL> as a set.`, one per repo the issues were filed in, naming
that repo's issues. After the same read, ask "Spec-review these issues now?"
with the same two options, the "Not now" description naming these prompts in
place of `review <URL> as a spec`. "With no reviewer set up" applies to a batch
with the same substitution, its "Not now" giving the prompts in the flow's
report and going on with the flow.

On "Spec-review it now", go straight to `references/spec-review-rounds.md`,
"Spawn the reviewer", without its "Who runs the spec review?" picker, and
dispatch once per prompt, with that prompt in place of its
`Review <URL> as a spec.`; answer each round per its "Answering". On "Not now",
give the prompts to paste in the flow's report and go on with the flow.

When spec reviews run without asking, take "Spec-review it now" for the batch
as for a single issue, unless the operator said in advance not to review it.
Otherwise, in delegated mode, take "Not now" and give the line
`Filed, spec review not run: <URL>` for each issue, as for a single issue, and
then the prompts.

## Reporting a gap upstream

An issue filed against someone else's project — reporting that tooling you
installed doesn't fit your case — is governed by the always-on rule "When
shipped tooling doesn't fit, tell the user", not by the operator's own
conventions. Two constraints that don't apply to an issue in your own repo:
it is published under the user's identity to a project they don't control, so
it is filed with their own `gh issue create`, not as the author role, and only if they ask for it and only after they have approved the exact
text; and the body is written from the **generic** case, so the session that
exposed the gap contributes the shape of the problem and none of its content.
Everything `references/creating.md` says about being self-documenting still applies to what remains, without the Overview and the fold.
