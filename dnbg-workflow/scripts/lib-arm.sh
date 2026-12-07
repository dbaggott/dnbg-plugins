#!/usr/bin/env bash
# What the scripts that print a watch call share. Sourced, never executed.

shq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

# The author's first watch call on a PR, under its header, with no verdict
# handled, so one standing at head wakes it at once.
print_first_arm() {  # <scripts dir> <owner/repo> <pr> <head> <since> <round dir>
  printf '── arm ──\n"%s/watch-pr.sh" %s %s %s %s "" --role=author --round-dir=%s --last-verdict=\n' \
    "$1" "$2" "$3" "$4" "$5" "$(shq "$6")"
}

# When a PR first went to review: the fields to select on a GraphQL
# `pullRequest`, and the jq that reads them from it. That is the first
# `ready_for_review` event when the PR was opened as a draft, and its creation
# otherwise: a first event that is a conversion to draft means it was opened
# ready. The first, so a PR sent back to draft keeps what was posted before.
# shellcheck disable=SC2034  # read by the scripts that source this
READY_FIELDS='createdAt
      timelineItems(itemTypes: [READY_FOR_REVIEW_EVENT, CONVERT_TO_DRAFT_EVENT], first: 1) {
        nodes { __typename ... on ReadyForReviewEvent { createdAt } }
      }'
# shellcheck disable=SC2034,SC2016  # as above; $e is jq's
READY_JQ='def first_ready: (.timelineItems.nodes // [])[0] as $e
  | if $e.__typename == "ReadyForReviewEvent" then $e.createdAt else .createdAt end // "";'
