# Reviewer: repo settings you cannot read

Part of the `reviewer` skill. `<skill-dir>` is the skill's Base directory.

Branch protection and rulesets take **admin** to read, so from write access the
endpoint answers 403 or 404 rather than the truth —
`<skill-dir>/../git-workflow/references/approval.md`
refuses the call for exactly that reason. These follow
from not knowing, and point in opposite directions on purpose:

- **Assume the direction that makes your behavior safe, not the convenient one.**
  For `required_conversation_resolution` (see `SKILL.md`'s "Post the review") that means
  assuming it is *on*: an open thread you called non-blocking would then stop the
  merge. For a merge gate it means assuming there is *none*: a red build that
  nobody blocks is the case that ships broken code.
- **Never rest an instruction on one being on.** Rulesets are plan-gated — an
  organization ruleset needs GitHub Team or Enterprise — and plenty of repos that
  could have protection have simply never had it configured. On those repos
  nothing is ever `BLOCKED`, no check is required, and `reviewDecision` is always
  `null`, so a rule justified by "the merge is gated anyway" is justified by
  nothing. Every branch written to catch a bad state is then dead, and the
  permissive branch takes all the traffic.

`git-workflow`'s `plain` form, in that skill's `references/merge.md`, is the same posture
applied on the author's side.
