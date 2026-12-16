#!/usr/bin/env bash
#
# Claude Code's hook config, from the hook list (gen-hooks.sh). Every hook runs
# through hooks/adapters/claude.sh. Consecutive entries with the same event and
# matcher share one matcher group, in list order.
#
#   claude.sh <hook-list>    print hooks.json
#   claude.sh --path         print where it goes

set -euo pipefail

if [ "${1:-}" = --path ]; then
  echo dnbg-workflow/hooks/claude-hooks.json
  exit 0
fi

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
export DNBG_HARNESS=claude
# shellcheck source=../../../dnbg-workflow/scripts/lib-harness.sh
. "$root/dnbg-workflow/scripts/lib-harness.sh"

# Each capability's tool names, for jq to build matchers from.
tools=$(for c in shell file-edit question notify; do
  printf '%s\t%s\n' "$c" "$(harness_tool "$c" || true)"
done | jq -R -s 'split("\n") | map(select(length > 0) | split("\t") | {(.[0]): .[1]}) | add')

jq --argjson tools "$tools" '
  def event: {"session-start": "SessionStart", "subagent-start": "SubagentStart",
               "pre-tool": "PreToolUse", "post-tool": "PostToolUse",
               "turn-start": "UserPromptSubmit", "turn-end": "Stop"}[.event]
             // error("unknown event \(.event)");
  def matcher:
    if .capabilities then [.capabilities[] | $tools[.] // ""] | join("|")
    else .source end;
  def hook:
    {type: "command",
     command: ("\"${CLAUDE_PLUGIN_ROOT}\"/hooks/adapters/claude.sh "
               + (if .check then "check \(.check)" else "run \(.run)" end)),
     timeout: .timeout};
  map(select(.harnesses == null or (.harnesses | index("claude"))))
  | map(select((.capabilities // []) | all(($tools[.] // "") != "")))
  | map({event: event, matcher: matcher, hook: hook})
  | reduce .[] as $e ([];
      if length > 0 and .[-1].event == $e.event and .[-1].matcher == $e.matcher
      then .[-1].hooks += [$e.hook]
      else . + [{event: $e.event, matcher: $e.matcher, hooks: [$e.hook]}] end)
  | {hooks: (reduce .[] as $g ({};
      .[$g.event] += [(if $g.matcher then {matcher: $g.matcher} else {} end)
                      + {hooks: $g.hooks}]))}
' "$1"
