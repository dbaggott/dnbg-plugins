# Orchestrate: restarting on schedule

Part of the `orchestrate` skill. Read this once `SKILL.md`'s "Restart on
schedule" finds a restart due. Dispatch no new author from then on.

Wait until every author and shepherd in flight has a PR open or is waiting on
the operator, so a fresh agent can continue the pushed work. Then check every decision is on
the issue, and in the parent under a tracking issue, and stop your subagents.
A side review still running stops with them: give its prompt,
`review <URL> as a spec`, in your restart message, with each prompt you held
for Stop under "Not now", since the successor finds neither on GitHub.
Hand over every issue you hold a claim on, the parent and each child included:
`claim-issue.sh <owner>/<repo> <n> --handover --as=orchestrator`, which leaves
the claim standing and tells your successor it may take it without asking. One
that does not read `result=OK` is named in your restart message: its successor
will ask about it, as after a death. Then tell the operator that you are
restarting and why: they start a fresh session on the same URL, which resumes
from GitHub and re-claims under `SKILL.md`'s "On start, read everything from
GitHub".

Give your close-out, with `role: orchestrator`. With retrospectives on, run
`"<skill-dir>/../../scripts/write-retrospective.sh" --begin` and follow what it
prints. With them off, follow
`<skill-dir>/../process-review/references/retrospective.md`, "When a
retrospective is written". End on
your closing line, **Your move:**, with that session's prompt,
`orchestrate <issue URL>`, in a fenced block, per
`<skill-dir>/../findings-review/references/report.md`, "The closing line", and
notify, per the always-on rule "Notify when the operator owes an action".
