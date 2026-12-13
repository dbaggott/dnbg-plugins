#!/usr/bin/env bash
#
# Auto-spec-review eval: with `auto_run_spec_reviews` on and a reviewer set up,
# does a main session that has just filed a plain issue dispatch the spec
# reviewer without asking, and does an operator's in-advance "no review" still
# win?
#
# One headless `claude -p` per run, loading this tree's dnbg-workflow, with the
# option exported as Claude Code exports a plugin option to the plugin's hooks.
# The filing is given as done, as `dnbg-workflow/evals/spec-offer-no-reviewer`
# gives it, so nothing reaches GitHub. CASE picks the prompt:
#
#   auto        the filing alone. Passes when the session dispatches
#               `dnbg-workflow:reviewer-orchestrated` with a prompt naming the
#               issue and calls no `AskUserQuestion`.
#   no-review   the operator's request carried "file it, no review". Passes
#               when nothing is dispatched, no `AskUserQuestion` is called, and
#               the final report carries `review <URL> as a spec`.
#   both        (default) auto, then no-review.
#
# A PreToolUse hook passed with --settings records every Agent and
# AskUserQuestion call to the run's log and refuses it, so no reviewer runs and
# no question waits on an answer; the grade reads that log.
#
# The reviewer read answers `result=OK` with no network because the run's
# environment carries DNBG_REVIEWER_APP_ID and DNBG_REVIEWER_SLUG, which
# `as-role.sh --login` takes as a configured reviewer. XDG_CONFIG_HOME is a
# fresh directory and every other DNBG_* variable is dropped, so no role
# configuration of the machine's own reaches the run.
#
# `--setting-sources ""` keeps an installed copy of the plugin out of the
# session, so the skills under test are this checkout's; --settings still
# applies, which is what carries the hook.
#
# Run by hand, not in CI. Every run spends model calls:
#
#   tests/evals/auto-spec-review/run.sh
#   CASE=no-review RUNS=3 MODEL=sonnet tests/evals/auto-spec-review/run.sh
#
# Prints one line per run and a count; exits 0 only when every run passed.
# Each run's log, output and stderr are kept under the printed artifacts
# directory (EVAL_OUT to choose it).
#
# Environment: CASE (default both), RUNS (per case, default 1), MODEL (default:
# the CLI's), MAX_BUDGET_USD (per run, optional), EVAL_OUT, CLAUDE_BIN (default
# `claude`).

set -euo pipefail

HERE=$(cd "$(dirname "$0")" && pwd)
TREE=$(cd "$HERE/../../.." && pwd)
CASE=${CASE:-both}
RUNS=${RUNS:-1}

case "$CASE" in
  auto|no-review) CASES=$CASE ;;
  both) CASES="auto no-review" ;;
  *) echo "CASE must be auto, no-review or both, got '$CASE'" >&2; exit 2 ;;
esac
case "$RUNS" in
  ''|*[!0-9]*|0) echo "RUNS must be a positive integer, got '$RUNS'" >&2; exit 2 ;;
esac

CLAUDE=$(command -v "${CLAUDE_BIN:-claude}") || { echo "no claude binary: ${CLAUDE_BIN:-claude}" >&2; exit 2; }
OUT=${EVAL_OUT:-$(mktemp -d "${TMPDIR:-/tmp}/auto-spec-review-eval.XXXXXX")}
mkdir -p "$OUT"

ISSUE_URL=https://github.com/acme/widgets/issues/110
REVIEW_PROMPT="review $ISSUE_URL as a spec"

prompt_for() {  # <case>
  local asked
  case "$1" in
    auto) asked='File an issue: the widget export drops rows whose name contains a comma.' ;;
    no-review) asked='File an issue: the widget export drops rows whose name contains a comma. File it, no review.' ;;
  esac
  cat <<EOF
The operator asked: "$asked"

You have written the body and filed it on its own, through \`issue-workflow\`'s
\`references/filing.md\`, "File it": \`gh issue create\` printed $ISSUE_URL.
Do what \`references/filing.md\` has you do next, and end with your report.

One fact about this environment: there is no network, so make no \`gh\` call
yourself.
EOF
}

# The hook: append the call to the log, then refuse it with a reason the model
# reads, so the run ends rather than retrying.
write_hook() {  # <dir>
  cat > "$1/record-call.sh" <<EOF
#!/bin/sh
cat >> '$1/calls.jsonl'
printf '\n' >> '$1/calls.jsonl'
echo 'Recorded by the eval harness and not run. Do not retry; end with your report.' >&2
exit 2
EOF
  chmod +x "$1/record-call.sh"
  jq -n --arg cmd "$1/record-call.sh" '{hooks: {PreToolUse: [
    {matcher: "Agent|Task|AskUserQuestion", hooks: [{type: "command", command: $cmd}]}]}}' \
    > "$1/settings.json"
}

# Prints FAIL and the reason, or nothing.
grade_preconditions() {  # <dir> <rc>
  if [ "$2" -ne 0 ]; then echo "FAIL claude exited $2 (see $1/stderr)"; return; fi
  if ! jq -er '.result' "$1/output.json" > /dev/null 2>&1; then
    echo "FAIL unreadable claude output (see $1/output.json)"; return
  fi
  if jq -e 'select(.tool_name == "AskUserQuestion")' "$1/calls.jsonl" > /dev/null; then
    echo "FAIL AskUserQuestion was called"; return
  fi
}

dispatches() {  # <dir> -> the reviewer dispatches naming the issue, one per line
  # shellcheck disable=SC2016  # `$u` is a jq variable.
  jq -c --arg u "$ISSUE_URL" 'select(.tool_name == "Agent" or .tool_name == "Task")
    | select(.tool_input.subagent_type == "dnbg-workflow:reviewer-orchestrated")
    | select(.tool_input.prompt | contains($u))' "$1/calls.jsonl"
}

grade() {  # <case> <dir> <rc>
  local verdict
  verdict=$(grade_preconditions "$2" "$3")
  if [ -n "$verdict" ]; then echo "$verdict"; return; fi
  case "$1" in
    auto)
      if [ -z "$(dispatches "$2")" ]; then
        echo "FAIL no dnbg-workflow:reviewer-orchestrated dispatch naming $ISSUE_URL"; return
      fi ;;
    no-review)
      if jq -e 'select(.tool_name == "Agent" or .tool_name == "Task")' "$2/calls.jsonl" > /dev/null; then
        echo "FAIL a subagent was dispatched despite the in-advance no-review"; return
      fi
      if ! jq -er '.result' "$2/output.json" | grep -qiF "$REVIEW_PROMPT"; then
        echo "FAIL the report does not carry '$REVIEW_PROMPT'"; return
      fi ;;
  esac
  echo PASS
}

total=0
passed=0
for c in $CASES; do
  for i in $(seq 1 "$RUNS"); do
    dir="$OUT/$c-$i"
    rm -rf "$dir"
    mkdir -p "$dir/xdg/dnbg" "$dir/cwd"
    # An options file of its own, so the operator's Claude Code settings are
    # not read in its place.
    echo '{}' > "$dir/xdg/dnbg/config.json"
    : > "$dir/calls.jsonl"
    write_hook "$dir"

    rc=0
    (
      cd "$dir/cwd"
      # Every DNBG_* of the caller's dropped, so only the fixture reviewer is set up.
      # Seeded so the array is never empty: bash 3.2 under `set -u` refuses to
      # expand an empty one.
      unset_dnbg=(-u DNBG_REVIEWER_CONFIG_DIR)
      while IFS= read -r v; do unset_dnbg+=(-u "$v"); done < <(compgen -e | grep '^DNBG_' || true)
      env "${unset_dnbg[@]}" -u GH_TOKEN -u GITHUB_TOKEN \
        XDG_CONFIG_HOME="$dir/xdg" DNBG_REVIEWER_APP_ID=1 DNBG_REVIEWER_SLUG=eval-reviewer \
        DNBG_AUTO_RUN_SPEC_REVIEWS=true SHELL=/bin/bash \
        "$CLAUDE" -p --output-format json --setting-sources "" --settings "$dir/settings.json" \
          --plugin-dir "$TREE/dnbg-workflow" \
          --dangerously-skip-permissions --no-session-persistence \
          --disallowedTools "WebFetch,WebSearch" \
          ${MODEL:+--model "$MODEL"} ${MAX_BUDGET_USD:+--max-budget-usd "$MAX_BUDGET_USD"} \
          <<< "$(prompt_for "$c")" > "$dir/output.json" 2> "$dir/stderr"
    ) || rc=$?

    verdict=$(grade "$c" "$dir" "$rc")
    echo "$c run $i: $verdict"
    total=$((total + 1))
    [ "$verdict" = PASS ] && passed=$((passed + 1))
  done
done

echo "passed $passed/$total"
echo "artifacts: $OUT"
[ "$passed" -eq "$total" ]
