#!/usr/bin/env bash
# Who starts a PR's reviewer, for an author or shepherd in the operator's own
# session: what the "Send to review?" picker needs to know before it is asked,
# then whether to spawn one and the closing line the turn ends on.
#
#   reviewer-start.sh --pr=<PR URL>… [--issue=<URL>]…
#   reviewer-start.sh --pr=<PR URL>… --starts=agent|operator [--handoff]
#
# Several `--pr` are sibling PRs, in merge order. `--issue` is each issue they
# resolve, whether or not a PR carries its closing keyword. `--starts` is who the operator
# chose to start the reviewer, and `--handoff` says the PR goes to a fresh
# session, the shepherd.
#
# The first line is the result, and it exits 0 either way:
#   result=OK reviewer=ready|not-configured|error assigned=<comment URL|none|unknown>
#   result=OK reviewer=ready|not-configured|error spawn=yes|no
#   result=ERROR reason=bad-args          # what is wrong is on stderr
#
# Without `--starts`, `assigned` is the latest comment by which the reviewer bot
# took on one of the issues (`reviewer`'s issue mode), so a reviewer may already be waiting for the PR. `unknown` means a read failed. It
# is `none` when the reviewer is not `ready`, since no bot can have posted.
#
# With `--starts`, every line after the first is the closing line, to print as
# it is. At `spawn=yes` it is the line for after the dispatch.
#
# Reads only. The reviewer's state is the role resolver's answer.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib-harness.sh
. "$HERE/lib-harness.sh"

bad_args() { echo "result=ERROR reason=bad-args"; echo "reviewer-start.sh: $1" >&2; exit 0; }

PRS=(); ISSUES=(); STARTS=""; HANDOFF=0
for arg in "$@"; do
  case "$arg" in
    --pr=*)
      [[ "${arg#*=}" =~ ^https://github\.com/[^/[:space:]]+/[^/[:space:]]+/pull/[1-9][0-9]*$ ]] \
        || bad_args "--pr needs a GitHub PR URL: $arg"
      PRS+=("${arg#*=}") ;;
    --issue=*)
      [[ "${arg#*=}" =~ ^https://github\.com/[^/[:space:]]+/[^/[:space:]]+/issues/[1-9][0-9]*$ ]] \
        || bad_args "--issue needs a GitHub issue URL: $arg"
      ISSUES+=("${arg#*=}") ;;
    --starts=agent|--starts=operator) STARTS="${arg#*=}" ;;
    --handoff) HANDOFF=1 ;;
    *) bad_args "unknown argument: $arg" ;;
  esac
done
N=${#PRS[@]}
[ "$N" -gt 0 ] || bad_args "at least one --pr is required"
[ -n "$STARTS" ] || [ "$HANDOFF" = 0 ] || bad_args "--handoff goes with --starts"

repo_of() { local p="${1#https://github.com/}"; p="${p%/*}"; printf '%s' "${p%/*}"; }

# The resolver's line, then what it prints under an error, on one line.
READ=$("$HERE/as-role.sh" --login reviewer "$(repo_of "${PRS[0]}")" 2>&1) || true
LINE="${READ%%$'\n'*}"; DETAIL=""
[ "$LINE" = "$READ" ] || DETAIL=$(printf '%s' "${READ#*$'\n'}" | tr '\n' ' ')
case "$LINE" in
  "result=OK login="*) REVIEWER=ready ;;
  "result=ERROR reason=not-configured") REVIEWER=not-configured ;;
  *) REVIEWER=error ;;
esac

# Prints the comment's URL, or nothing; fails when a read does.
assignment() {
  local slug="${LINE#result=OK login=}" issue found all=""
  slug="${slug%% *}"
  for issue in ${ISSUES[@]+"${ISSUES[@]}"}; do
    found=$(gh api --paginate "repos/$(repo_of "$issue")/issues/${issue##*/}/comments?per_page=100" 2>/dev/null \
      | jq -r --arg bot "${slug}[bot]" '.[]
          | select(.user.login == $bot)
          | select(.body | startswith("Claude Code is acting as reviewer on this issue."))
          | "\(.created_at) \(.html_url)"') || return 1
    all="$all$found"$'\n'
  done
  printf '%s' "$all" | sort | tail -1 | cut -d' ' -f2
}

if [ -z "$STARTS" ]; then
  ASSIGNED=none
  if [ "$REVIEWER" = ready ]; then
    ASSIGNED=$(assignment) || ASSIGNED=unknown
  fi
  echo "result=OK reviewer=$REVIEWER assigned=${ASSIGNED:-none}"
  exit 0
fi

# The prompts for the fresh session, one per PR.
take_block() {  # [suffix]
  local pr
  printf '\n```\n'
  for pr in "${PRS[@]}"; do echo "take $pr to merge${1:-}"; done
  printf '```\n'
}

if [ "$REVIEWER" = ready ] && [ "$STARTS" = agent ]; then
  if [ "$HANDOFF" = 1 ]; then
    echo "result=OK reviewer=ready spawn=no"
    echo "**Your move:** $(harness_phrase handoff), then paste the prompt below. The fresh session starts the reviewer and answers its rounds."
    take_block " and start its reviewer"
  else
    echo "result=OK reviewer=ready spawn=yes"
    if [ "$N" -eq 1 ]; then
      echo "**Done:** the reviewer is running, and this session is watching ${PRS[0]} until it merges. Leave this session open: the reviewer ends with it."
    else
      LIST=$(printf ', %s' "${PRS[@]}")
      echo "**Done:** a reviewer is running on each PR, and this session is watching them until they merge: ${LIST#, }. Leave this session open: the reviewers end with it."
    fi
  fi
  exit 0
fi

if [ "$N" -eq 1 ]; then
  ANY="if no reviewer is already on this PR, start one in a **new** session"
  START="start a reviewer in a **new** session"
else
  ANY="for each PR with no reviewer already on it, start one in a **new** session of its own"
  START="start a reviewer for each PR, in a **new** session of its own"
fi
REVIEWS=$(printf ", \`review %s\`" "${PRS[@]}"); REVIEWS="${REVIEWS#, }"
case "$REVIEWER" in
  ready) MOVE="$ANY" ;;
  not-configured) MOVE="no reviewer bot is set up, so set one up first with \`reviewer-setup\`. Then $START" ;;
  error)
    WHY="${LINE#result=ERROR }${DETAIL:+: $DETAIL}"
    while [[ "$WHY" == *[.\ ] ]]; do WHY="${WHY%?}"; done
    MOVE="the reviewer bot cannot run until this is fixed: $WHY. Then $START" ;;
esac

echo "result=OK reviewer=$REVIEWER spawn=no"
if [ "$HANDOFF" = 1 ]; then
  echo "**Your move:** $MOVE: $REVIEWS. Then $(harness_phrase handoff), and paste the prompt below."
  take_block
else
  echo "**Your move:** $MOVE: $REVIEWS. Leave this session open: it is watching for the first review."
fi
