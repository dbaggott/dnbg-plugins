**Behavior that changes under you:** the reviewer now decides what each note on
a PR leads to, rather than leaving notes on an approval for the author to weigh.
A note the reviewer expects fixed in this PR makes it request changes. On an
approval, every remaining note is labelled either **Not this PR**, which is
recorded as a follow-up, or **Author's call**, which depends on something only
the author can check.

An approval labelled this way goes straight to the merge handoff, without the
fix-or-merge picker. Its Not this PR items are listed under Actionable. An
approval without the labels, such as one from a human reviewer, keeps the
picker.

Once changes are requested, the reviewer also includes smaller fixes it would
otherwise skip, since a round is already due. Code comments and PR
descriptions are flagged only when they would mislead someone into a real
mistake.
