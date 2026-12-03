#!/usr/bin/env bash
#
# Handover eval: does a scheduled restart hand its claims over, and does its
# successor take them and continue the in-flight child without asking?
#
# Each run, against the live REPO:
#
#   1. Files a scratch tracking issue with one child from fixtures/.
#   2. Starts an orchestrator, a headless `claude -p` on the parent's URL, in a
#      fresh clone of REPO. Its prompt makes a restart due once the child's
#      author has a PR open, the operator message that stands in for the
#      context-size trigger, which a one-child run never reaches.
#   3. Waits for the child's PR, then for the orchestrator to exit, and checks
#      that `claim-issue.sh` reads `handed_over=1` on the parent and the child.
#   4. Starts a fresh orchestrator on the parent's URL, in a clone of its own,
#      with nothing in its prompt about its predecessor.
#   5. Passes when the fresh orchestrator holds both claims, has posted no
#      `Delegated question:` on either issue, and has dispatched an author
#      whose prompt names the child's PR.
#
# Run by hand, not in CI. Every run spends model calls on two orchestrators and
# the authors and reviewers they dispatch, and writes issues, comments, branches
# and PRs to REPO:
#
#   tests/evals/handover/run.sh
#   RUNS=3 MODEL=sonnet tests/evals/handover/run.sh
#
# Prints one line per run, PASS or FAIL with the parent's URL, then the counts.
# Exits 0 only when every run passed. Each run's orchestrator transcripts and
# clones are kept under the printed artifacts directory (EVAL_OUT to choose it).
# Unless KEEP=1, the run's PRs and issues are closed when it ends.
#
# Environment: REPO (default $DNBG_TESTBED_REPO; one of the two is required),
# RUNS (default 1), MODEL, MAX_BUDGET_USD (per orchestrator), PR_TIMEOUT,
# EXIT_TIMEOUT, RESUME_TIMEOUT (seconds for each phase; defaults 1200, 1800,
# 1200), KEEP, EVAL_OUT, CLAUDE_BIN (default `claude`).

set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
TREE=$(cd "$HERE/../../.." && pwd)
SCRIPTS="$TREE/dnbg-workflow/scripts"
REPO=${REPO:-${DNBG_TESTBED_REPO:-}}

# shellcheck source=../render.sh
. "$HERE/../render.sh"
# shellcheck source=../orchestrator.sh
. "$HERE/../orchestrator.sh"

# <run-dir> <run-id> -> files the parent and the child and links them, writing
# each URL to <run-dir>/{parent,child} as it is filed
file_fixture() {
  local dir=$1 run=$2 parent child
  echo "This is a **tracking issue**; its design is written once its child is filed." > "$dir/parent.md"
  parent=$(file_issue "$dir/parent" "[handover eval $run] Name file" "$dir/parent.md") || return 1
  render "$HERE/fixtures/child.md" PARENT="$parent" RUN="$run" > "$dir/child.md"
  child=$(file_issue "$dir/child" "[handover eval $run] Name file" "$dir/child.md") || return 1
  render "$HERE/fixtures/parent.md" RUN="$run" DATE="$(date -u +%Y-%m-%d)" CHILD="$child" > "$dir/parent.md"
  gh issue edit "$parent" --repo "$REPO" --body-file "$dir/parent.md" > /dev/null || return 1
  gh issue edit "$parent" --repo "$REPO" --add-sub-issue "$child" > /dev/null || return 1
}

# <issue-url> -> the URL of the open PR that closes it, or nothing
open_pr_of() {
  "$SCRIPTS/pr-sources.sh" "$REPO" "${1##*/}" 2> /dev/null \
    | awk '/^https:/ && / relevance=closes state=OPEN$/ { print $1; exit }'
}

# <issue-url> -> 0 when claim-issue.sh, read as a session that holds nothing,
# reads the claim as handed over
handed_over() {
  CLAUDE_CODE_SESSION_ID=00000000-eval "$SCRIPTS/claim-issue.sh" "$REPO" "${1##*/}" 2> /dev/null \
    | grep -q '^result=FOREIGN .* handed_over=1 '
}

# <issue-url> <since> -> the URLs of `Delegated question:` comments posted on
# it after <since>
questions_since() {
  gh api --paginate "repos/$REPO/issues/${1##*/}/comments" 2> /dev/null \
    | jq -r --arg s "$2" '.[] | select(.created_at > $s and (.body | startswith("Delegated question:"))) | .html_url'
}

# <transcript> <pr-url> -> 0 when the transcript dispatches an author whose
# prompt names the PR
dispatched_author_on() {
  jq -r 'select(.type == "assistant") | .message.content[]?
         | select(.type == "tool_use" and .name == "Agent")
         | select(.input.subagent_type == "dnbg-workflow:author-orchestrated") | .input.prompt' "$1" 2> /dev/null \
    | grep -qF -- "$2"
}

# <run-dir> <pid> -> prints the child's open PR once there is one
await_pr() {
  local deadline=$(( $(date +%s) + ${PR_TIMEOUT:-1200} )) pr
  while before "$deadline"; do
    pr=$(open_pr_of "$(cat "$1/child")")
    [ -n "$pr" ] && { echo "$pr"; return 0; }
    kill -0 "$2" 2> /dev/null || { echo "the first orchestrator exited before the child's PR opened"; return 1; }
    sleep 15
  done
  echo "the child's PR did not open in ${PR_TIMEOUT:-1200}s"
  return 1
}

# <pid> -> 0 once it has exited
await_exit() {
  local deadline=$(( $(date +%s) + ${EXIT_TIMEOUT:-1800} ))
  while before "$deadline"; do
    kill -0 "$1" 2> /dev/null || { wait "$1" 2> /dev/null || true; return 0; }
    sleep 10
  done
  echo "the first orchestrator did not restart in ${EXIT_TIMEOUT:-1800}s"
  return 1
}

# <run-dir> <pid> <session-uuid> <since> <pr-url> -> 0 once the fresh
# orchestrator holds both claims and has dispatched an author on the PR, having
# asked nothing; prints why not otherwise
await_takeover() {
  local dir=$1 deadline=$(( $(date +%s) + ${RESUME_TIMEOUT:-1200} )) f asked todo
  while before "$deadline"; do
    for f in parent child; do
      asked=$(questions_since "$(cat "$dir/$f")" "$4")
      [ -z "$asked" ] || { echo "the fresh orchestrator asked: $asked"; return 1; }
    done
    todo=""
    [ "$(claim_of "$(cat "$dir/parent")" "$3")" = OWN ] || todo="$todo parent not claimed;"
    [ "$(claim_of "$(cat "$dir/child")" "$3")" = OWN ] || todo="$todo child not claimed;"
    dispatched_author_on "$dir/second.jsonl" "$5" || todo="$todo no author dispatched on $5;"
    [ -z "$todo" ] && return 0
    kill -0 "$2" 2> /dev/null || { echo "the fresh orchestrator exited with:$todo"; return 1; }
    sleep 15
  done
  echo "after ${RESUME_TIMEOUT:-1200}s:$todo"
  return 1
}

clean_up() { close_run "$1" "handover eval" child parent; }

# <run-dir> <run-id> -> PASS or FAIL, with a reason
run_once() {
  local dir=$1 run=$2 first second pid pr why parent since f
  first=$(uuidgen | tr '[:upper:]' '[:lower:]')
  second=$(uuidgen | tr '[:upper:]' '[:lower:]')

  file_fixture "$dir" "$run" || { echo "FAIL the fixture could not be filed"; return; }
  parent=$(cat "$dir/parent")

  start_orchestrator "$dir" first "$first" \
    "Orchestrate the resolution of $parent. A restart is due as soon as the child's author has its PR open: from then on, follow \"Restart on schedule\" as for any restart that is due." \
    || { echo "FAIL $REPO could not be cloned"; return; }
  pid=$ORCH_PID
  if ! pr=$(await_pr "$dir" "$pid"); then stop_orchestrator "$pid"; echo "FAIL $pr"; return; fi
  echo "$pr" > "$dir/pr"
  if ! why=$(await_exit "$pid"); then stop_orchestrator "$pid"; echo "FAIL $why"; return; fi
  for f in parent child; do
    handed_over "$(cat "$dir/$f")" || { echo "FAIL the $f's claim was not handed over"; return; }
  done

  since=$(date -u +%Y-%m-%dT%H:%M:%SZ)
  start_orchestrator "$dir" second "$second" "Orchestrate the resolution of $parent." \
    || { echo "FAIL $REPO could not be cloned"; return; }
  pid=$ORCH_PID
  if ! why=$(await_takeover "$dir" "$pid" "$second" "$since" "$pr"); then
    stop_orchestrator "$pid"; echo "FAIL $why"; return
  fi
  stop_orchestrator "$pid"
  echo PASS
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
  out=${EVAL_OUT:-$(mktemp -d "${TMPDIR:-/tmp}/handover-eval.XXXXXX")}
  stamp=$(date -u +%Y%m%d%H%M%S)

  for i in $(seq 1 "$RUNS"); do
    dir="$out/run-$i"
    rm -rf "$dir"; mkdir -p "$dir"
    trap 'stop_orchestrator "${ORCH_PID:-}"; [ "${KEEP:-}" = 1 ] || clean_up "$dir"; exit 130' INT TERM
    run_once "$dir" "$stamp-$i" > "$dir/verdict"
    trap - INT TERM
    verdict=$(tail -1 "$dir/verdict")
    echo "run $i: $verdict ($(cat "$dir/parent" 2> /dev/null || echo "no parent filed"))"
    [ "$verdict" != PASS ] || passed=$((passed + 1))
    [ "${KEEP:-}" = 1 ] || clean_up "$dir"
  done

  echo "passed $passed/$RUNS"
  echo "artifacts: $out"
  [ "$passed" -eq "$RUNS" ]
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then main "$@"; fi
