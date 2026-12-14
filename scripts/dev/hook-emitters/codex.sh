#!/usr/bin/env bash
#
# Codex's hook config, from the hook list (gen-hooks.sh). Codex reads Claude's
# format; this file differs in running every hook through
# hooks/adapters/codex.sh, and in each session-start and subagent-start
# handler's `additionalContextLimit`, the tokens above which Codex moves a
# hook's context out to a file. 24,000 tokens is the always-on payload's limit
# in bytes (R9), so no payload under that limit is moved. The Codex manifest
# names this file, which replaces Codex's default hooks/hooks.json.
#
# A check ships whole or not at all: when one of its entries names a capability
# Codex has no tool for, every entry of that check is left out. Consecutive
# entries with the same event and matcher share one matcher group, in list order.
# Its adapter maps no turn or session-start event for a check, so the turn
# entries and a session-start entry that names a check are left out.
#
#   codex.sh <hook-list>    print codex-hooks.json
#   codex.sh --path         print where it goes

set -euo pipefail

if [ "${1:-}" = --path ]; then
  echo dnbg-workflow/hooks/codex-hooks.json
  exit 0
fi

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
export DNBG_HARNESS=codex
# shellcheck source=../../../dnbg-workflow/scripts/lib-harness.sh
. "$root/dnbg-workflow/scripts/lib-harness.sh"

# Each capability's tool names, for jq to build matchers from.
tools=$(for c in shell file-edit question notify; do
  printf '%s\t%s\n' "$c" "$(harness_tool "$c" || true)"
done | jq -R -s 'split("\n") | map(select(length > 0) | split("\t") | {(.[0]): .[1]}) | add')

jq --argjson tools "$tools" '
  def runnable: (.capabilities // []) | all(($tools[.] // "") != "");
  def event: {"session-start": "SessionStart", "subagent-start": "SubagentStart",
               "pre-tool": "PreToolUse", "post-tool": "PostToolUse"}[.event]
             // error("unknown event \(.event)");
  def matcher:
    if .capabilities then [.capabilities[] | $tools[.]] | join("|")
    else .source end;
  def hook:
    {type: "command",
     command: ("\"${PLUGIN_ROOT}\"/hooks/adapters/codex.sh "
               + (if .check then "check \(.check)" else "run \(.run)" end)),
     timeout: .timeout}
    + (if .event == "session-start" or .event == "subagent-start"
       then {additionalContextLimit: 24000} else {} end);
  ([.[] | select(runnable | not) | .check // empty]) as $unshipped
  | map(select(.check == null or (.check | IN($unshipped[]) | not)))
  | map(select((.event | IN("turn-start", "turn-end")) or (.event == "session-start" and .check) | not))
  | map({event: event, matcher: matcher, hook: hook})
  | reduce .[] as $e ([];
      if length > 0 and .[-1].event == $e.event and .[-1].matcher == $e.matcher
      then .[-1].hooks += [$e.hook]
      else . + [{event: $e.event, matcher: $e.matcher, hooks: [$e.hook]}] end)
  | {hooks: (reduce .[] as $g ({};
      .[$g.event] += [(if $g.matcher then {matcher: $g.matcher} else {} end)
                      + {hooks: $g.hooks}]))}
' "$1"
