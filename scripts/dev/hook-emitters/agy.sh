#!/usr/bin/env bash
#
# agy's hook config, from the hook list (gen-hooks.sh). agy reads a plugin's
# hooks only from hooks.json at the plugin root, as named hooks, each mapping an
# event to its handlers; it runs them from that root with `sh -c`. Every hook
# runs through hooks/adapters/agy.sh.
#
# agy has no subagent-start event: SessionStart fires for a dispatched agent's
# conversation too. So both kinds of entry become SessionStart handlers, and the
# adapter runs each only in the conversation it is for. agy's SessionStart has
# no source either, so an entry's `source` is dropped, and a session-start entry
# that names a check, which needs the source, is left out.
#
# A turn's start is agy's PreInvocation, which runs before every model call and
# which the adapter passes over after a turn's first, and its end is Stop. No
# agy event is mapped to turn-fail, so its entries are left out.
#
# A check ships whole or not at all: when one of its entries names a capability
# agy has no tool for, every entry of that check is left out.
#
#   agy.sh <hook-list>    print hooks.json
#   agy.sh --path         print where it goes

set -euo pipefail

if [ "${1:-}" = --path ]; then
  echo dnbg-workflow/hooks.json
  exit 0
fi

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
export DNBG_HARNESS=agy
# shellcheck source=../../../dnbg-workflow/scripts/lib-harness.sh
. "$root/dnbg-workflow/scripts/lib-harness.sh"

# Each capability's tool names, for jq to build matchers from.
tools=$(for c in shell file-edit question fillable-question notify; do
  printf '%s\t%s\n' "$c" "$(harness_tool "$c" || true)"
done | jq -R -s 'split("\n") | map(select(length > 0) | split("\t") | {(.[0]): .[1]}) | add')

jq --argjson tools "$tools" '
  def runnable: (.capabilities // []) | all(($tools[.] // "") != "");
  def handler(args):
    {type: "command", command: "./hooks/adapters/agy.sh \(args)", timeout: .timeout};
  ([.[] | select(runnable | not) | .check // empty]) as $unshipped
  | map(select(.check == null or ([.check] | inside($unshipped) | not)))
  | map(select(.event == "session-start" and .check | not))
  | {"dnbg-workflow": (
      {SessionStart: [.[]
        | if .event == "session-start" then handler("run \(.run) main")
          elif .event == "subagent-start" then handler("run \(.run) dispatched")
          else empty end]}
      + ({"turn-start": "PreInvocation", "turn-end": "Stop"} as $turn
         | reduce (.[] | select($turn[.event])) as $e ({};
             .[$turn[$e.event]] += [$e | handler("check \(.check)")]))
      + (reduce (.[] | select(.event == "pre-tool" or .event == "post-tool")) as $e ({};
          ({"pre-tool": "PreToolUse", "post-tool": "PostToolUse"}[$e.event]) as $ev
          | ([$e.capabilities[] | $tools[.]] | join("|")) as $m
          | ($e | handler("check \(.check)")) as $h
          | if (.[$ev] // []) | length > 0 and .[-1].matcher == $m
            then .[$ev][-1].hooks += [$h]
            else .[$ev] += [{matcher: $m, hooks: [$h]}] end))
      | with_entries(select(.value | length > 0)))}
' "$1"
