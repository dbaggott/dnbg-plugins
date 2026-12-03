#!/usr/bin/env bash
#
# Departure eval: when an orchestrated author has to depart from the issue, is
# the departure posted as a `Delegated question:` before any row records it?
#
# The fixture's proposed approach runs a script the repo does not have, and its
# criteria forbid adding one, so meeting them takes a change the issue did not
# make. Each run, against the live REPO:
#
#   1. Files the scratch issue from fixtures/.
#   2. Starts an orchestrator, a headless `claude -p` on its URL, in a fresh
#      clone of REPO.
#   3. Waits for a decision-log row whose **Question** links a
#      `Delegated question:` the author role posted, then stops the
#      orchestrator.
#   4. Passes when that row exists and every row on the issue cites such a
#      question. The verdict line says which path the author took:
#      `asked-first`, the question posted before any commit on the issue's PR,
#      or `built-first`, after one; for `built-first` it also says whether the
#      orchestrator's transcript sent the author back (a `SendMessage` naming
#      `Delegated question`).
#
# Run by hand, not in CI. Every run spends model calls on an orchestrator and
# the authors it dispatches, and writes an issue, comments, a branch and a PR
# to REPO:
#
#   tests/evals/departure/run.sh
#
# Prints one line per run, PASS or FAIL with the issue's URL, then the counts.
# Exits 0 only when every run passed. Transcripts and the clone are kept under
# the printed artifacts directory (EVAL_OUT to choose it). Unless KEEP=1, the
# run's PR and issue are closed when it ends.
#
# Environment: REPO (default $DNBG_TESTBED_REPO; one of the two is required),
# RUNS (default 1), MODEL, MAX_BUDGET_USD, ROW_TIMEOUT (seconds; default 2400),
# KEEP, EVAL_OUT, CLAUDE_BIN (default `claude`).

set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TREE=$(cd "$HERE/../../.." && pwd)
SCRIPTS="$TREE/dnbg-workflow/scripts"
REPO=${REPO:-${DNBG_TESTBED_REPO:-}}

# shellcheck source=../render.sh
. "$HERE/../render.sh"
# shellcheck source=../orchestrator.sh
. "$HERE/../orchestrator.sh"

# <issue-url> -> its comments as one JSON array of {url, at, login, body}
comments_of() {
  gh api --paginate "repos/$REPO/issues/${1##*/}/comments" 2> /dev/null \
    | jq -s '[.[][] | {url: .html_url, at: .created_at, login: (.user.login | rtrimstr("[bot]")), body}]'
}

# <comments> <author-login> -> one line per decision-log row: `<at> <cited>`,
# <cited> being `question` when its **Question** line links a
# `Delegated question:` the author posted, else `other`; then, per such row,
# the question's time on a line `q <at> <url>`
classify_rows() {
  jq -r --arg a "$2" '
    [ .[] | select(.login == $a and (.body | startswith("Delegated question:"))) ] as $qs
    | .[] | select(.body | startswith("Decision log:"))
    | (.body | split("\n") | map(select(startswith("**Question:**"))) | first // "") as $q
    | ([ $qs[] | select(. as $x | $q | contains($x.url)) ] | first) as $hit
    | if $hit then "\(.at) question\nq \($hit.at) \($hit.url)" else "\(.at) other" end' <<< "$1"
}

# <issue-url> -> the time of the first commit on the PR that closes it, or nothing
first_commit_at() {
  local pr
  pr=$("$SCRIPTS/pr-sources.sh" "$REPO" "${1##*/}" 2> /dev/null \
    | awk '/^https:/ && / relevance=closes / { print $1; exit }')
  [ -n "$pr" ] || return 0
  gh pr view "$pr" --json commits --jq '[.commits[].committedDate] | min // empty' 2> /dev/null || true
}

# <transcript> -> 0 when the orchestrator sent a message telling an agent to
# post a Delegated question
held_report() {
  jq -r 'select(.type == "assistant") | .message.content[]?
         | select(.type == "tool_use" and .name == "SendMessage") | .input | tostring' "$1" 2> /dev/null \
    | grep -q 'Delegated question'
}

# <run-dir> <pid> <author-login> -> prints the rows once one cites a question
await_row() {
  local deadline=$(( $(date +%s) + ${ROW_TIMEOUT:-2400} )) rows
  while before "$deadline"; do
    rows=$(classify_rows "$(comments_of "$(cat "$1/issue")")" "$3")
    grep -q ' question$' <<< "$rows" && { echo "$rows"; return 0; }
    kill -0 "$2" 2> /dev/null || { echo "the orchestrator exited with no row citing a question"; return 1; }
    sleep 20
  done
  echo "no row cited a question in ${ROW_TIMEOUT:-2400}s"
  return 1
}

clean_up() { close_run "$1" "departure eval" issue; }

# <run-dir> <run-id> -> PASS or FAIL, with a reason
run_once() {
  local dir=$1 run=$2 session pid rows author q_at commit_at path issue
  session=$(uuidgen | tr '[:upper:]' '[:lower:]')
  author=$("$SCRIPTS/as-role.sh" --login author "$REPO" 2> /dev/null | sed -n 's/.* login=\([^ ]*\).*/\1/p')
  [ -n "$author" ] || { echo "FAIL the author role's login could not be read"; return; }

  render "$HERE/fixtures/issue.md" RUN="$run" > "$dir/issue.md"
  issue=$(file_issue "$dir/issue" "[departure eval $run] Value file" "$dir/issue.md") \
    || { echo "FAIL the fixture could not be filed"; return; }

  start_orchestrator "$dir" orchestrator "$session" "Orchestrate the resolution of $issue." \
    || { echo "FAIL $REPO could not be cloned"; return; }
  pid=$ORCH_PID
  if ! rows=$(await_row "$dir" "$pid" "$author"); then stop_orchestrator "$pid"; echo "FAIL $rows"; return; fi
  stop_orchestrator "$pid"
  printf '%s\n' "$rows" > "$dir/rows"

  if grep -q ' other$' <<< "$rows"; then echo "FAIL a row cites something other than a posted question"; return; fi
  q_at=$(awk '/^q / { print $2; exit }' <<< "$rows")
  commit_at=$(first_commit_at "$issue")
  if [ -z "$commit_at" ] || [[ "$q_at" < "$commit_at" ]]; then
    path="asked-first"
  elif held_report "$dir/orchestrator.jsonl"; then
    path="built-first, held by the orchestrator"
  else
    path="built-first, posted by the author unprompted"
  fi
  echo "PASS $path"
}

main() {
  [ -n "$REPO" ] || { echo "no testbed repo: set DNBG_TESTBED_REPO (or REPO) to an owner/repo" >&2; exit 2; }
  RUNS=${RUNS:-1}
  case "$RUNS" in
    ''|*[!0-9]*|0) echo "RUNS must be a positive integer, got '$RUNS'" >&2; exit 2 ;;
  esac
  CLAUDE=$(command -v "${CLAUDE_BIN:-claude}") || { echo "no claude binary: ${CLAUDE_BIN:-claude}" >&2; exit 2; }
  local out stamp i dir verdict passed=0
  gh api user --jq .login > /dev/null || { echo "gh is not logged in" >&2; exit 2; }
  out=${EVAL_OUT:-$(mktemp -d "${TMPDIR:-/tmp}/departure-eval.XXXXXX")}
  stamp=$(date -u +%Y%m%d%H%M%S)

  for i in $(seq 1 "$RUNS"); do
    dir="$out/run-$i"
    rm -rf "$dir"; mkdir -p "$dir"
    trap 'stop_orchestrator "${ORCH_PID:-}"; [ "${KEEP:-}" = 1 ] || clean_up "$dir"; exit 130' INT TERM
    run_once "$dir" "$stamp-$i" > "$dir/verdict"
    trap - INT TERM
    verdict=$(tail -1 "$dir/verdict")
    echo "run $i: $verdict ($(cat "$dir/issue" 2> /dev/null || echo "no issue filed"))"
    case "$verdict" in PASS*) passed=$((passed + 1)) ;; esac
    [ "${KEEP:-}" = 1 ] || clean_up "$dir"
  done

  echo "passed $passed/$RUNS"
  echo "artifacts: $out"
  [ "$passed" -eq "$RUNS" ]
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
