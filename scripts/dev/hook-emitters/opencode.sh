#!/usr/bin/env bash
#
# opencode's hook config, from the hook list (gen-hooks.sh), read by the
# wrapper in opencode/plugin.ts, which runs every hook through
# hooks/adapters/opencode.sh. Each entry keeps its event and timeout, and a
# tool event's capabilities become opencode's tool names.
#
# A check ships only where every capability any of its entries names has a
# tool here: `check-picker-notify` pairs a question with a notification, and
# opencode gives the agent no notification tool (parent R6). The wrapper has
# no post-tool event, so an entry for one fails the generation. It has no turn
# event either, and runs only scripts at a session start, so the turn entries
# and a session-start entry that names a check are left out.
#
#   opencode.sh <hook-list>    print the config
#   opencode.sh --path         print where it goes

set -euo pipefail

if [ "${1:-}" = --path ]; then
  echo opencode/hooks.json
  exit 0
fi

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)
export DNBG_HARNESS=opencode
# shellcheck source=../../../dnbg-workflow/scripts/lib-harness.sh
. "$root/dnbg-workflow/scripts/lib-harness.sh"

tools=$(for c in shell file-edit question notify; do
  printf '%s\t%s\n' "$c" "$(harness_tool "$c" || true)"
done | jq -R -s 'split("\n") | map(select(length > 0) | split("\t") | {(.[0]): .[1]}) | add')

jq --argjson tools "$tools" '
  def missing: (.capabilities // []) | any(($tools[.] // "") == "");
  map(select(.harnesses == null or (.harnesses | index("opencode"))))
  | ([.[] | select(missing) | .check // empty]) as $dropped
  | map(select((.check // "") as $c | $dropped | index($c) | not))
  | map(select((.event | IN("turn-start", "turn-end")) or (.event == "session-start" and .check) | not))
  | map(
      if (.event | IN("session-start", "subagent-start", "pre-tool") | not)
      then error("opencode has no \(.event) hook") else . end
      | {event}
        + (if .capabilities then {tools: [.capabilities[] | $tools[.] | split("|")[]]} else {} end)
        + (if .source then {source} else {} end)
        + (if .check then {check} else {run} end)
        + {timeout})
' "$1"
