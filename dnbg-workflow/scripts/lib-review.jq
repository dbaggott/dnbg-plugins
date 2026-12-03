# What a review verdict comment is, for every script that reads one from an
# issue thread: `jq -L <scripts dir> 'include "lib-review"; …'`.

# A comment node's verdict, parsed from its first line, or empty when the
# comment is no verdict. A minimized comment is none: whoever hid it withdrew
# it, so the node needs its `isMinimized`. `k` is the kind (`Spec`, `Set` or
# `Project`), `m` what sits between "review" and the round, such as
# ` (design mode)`, `n` the round and `v` the verdict: READY or CHANGES
# REQUESTED for a spec or set review, ACCEPTED or CHANGES REQUESTED for a
# project review.
def review_head:
  select(.isMinimized != true)
  | (.body // "") | split("\n")[0] | rtrimstr("\r")
  | capture("^\\*\\*(?<k>Spec|Set|Project) review(?<m>[^*]*), round (?<n>[0-9]+): (?<v>READY|ACCEPTED|CHANGES REQUESTED)\\*\\*")
  | select(if .k == "Project" then .v != "READY" else .v != "ACCEPTED" end);

# A spec or set review's verdict, the kinds `issue-reviewer` posts.
def spec_review_head: review_head | select(.k != "Project");
