**Behavior that changes under you:** the reviewer now decides what each note on
a PR leads to, rather than leaving notes on an approval for the author to weigh.
A note the reviewer expects fixed in this PR makes it request changes. On an
approval, every remaining note is labelled either **Not this PR**, which is
recorded as a follow-up, or **Author's call**, which depends on something only
the author can check.

An approval labelled this way no longer asks you whether to fix its notes or
merge as-is: its Not this PR items are listed as follow-ups in the merge
handoff, and an Author's call item the author finds real is fixed, with one
more review. An approval without the labels, such as one from a human
reviewer, still asks.

Once changes are requested, the reviewer also includes smaller fixes it would
otherwise skip, since a round is already due. Code comments and PR
descriptions are flagged only when they would mislead someone into a real
mistake.
