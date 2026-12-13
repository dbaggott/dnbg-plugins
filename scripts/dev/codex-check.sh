#!/usr/bin/env bash
#
# Codex's static check: installs every plugin the repo's Codex marketplace
# lists into a fresh Codex home, then asks Codex's app server, started with
# `--strict-config`, what it loaded. Makes no model call and needs no sign-in.
#
#   scripts/dev/codex-check.sh
#
# Fails, naming what differs, unless:
#   - each plugin's skills are its skills/ directories, by name, with no error;
#   - dnbg-workflow's hooks are the handlers of hooks/codex-hooks.json, none of
#     them reporting a warning or an error;
#   - every session-start and subagent-start hook has additionalContextLimit
#     24000, so the always-on rules are never moved out to a file.

set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
CODEX_HOME=$(mktemp -d)
export CODEX_HOME
trap 'rm -rf "$CODEX_HOME"' EXIT
fail=0
err() { echo "codex-check: $1" >&2; fail=1; }

codex plugin marketplace add "$root" >/dev/null
plugins=$(jq -r '.plugins[].name' "$root/.agents/plugins/marketplace.json")
for p in $plugins; do codex plugin add "$p@dnbg" >/dev/null; done

coproc APP { exec codex app-server --strict-config 2>/dev/null; }
trap 'kill "$APP_PID" 2>/dev/null || true; rm -rf "$CODEX_HOME"' EXIT
# The result of request <id>, skipping the notifications the server sends.
ask() {  # <id> <method> <params-json>
  local line
  jq -n -c --argjson id "$1" --arg m "$2" --argjson p "$3" \
    '{jsonrpc: "2.0", id: $id, method: $m, params: $p}' >&"${APP[1]}"
  while IFS= read -r -t 60 line <&"${APP[0]}"; do
    [ "$(jq -r '.id // empty' <<<"$line")" = "$1" ] && { jq -c '.result.data[0]' <<<"$line"; return 0; }
  done
  echo "codex-check: no answer to $2" >&2; exit 1
}
ask 1 initialize '{"clientInfo":{"name":"codex-check","version":"1"}}' >/dev/null
echo '{"jsonrpc":"2.0","method":"initialized"}' >&"${APP[1]}"
skills=$(ask 2 skills/list "$(jq -n -c --arg c "$root" '{cwds: [$c]}')")
hooks=$(ask 3 hooks/list "$(jq -n -c --arg c "$root" '{cwds: [$c]}')")

for p in $plugins; do
  src=$(jq -r --arg p "$p" '.plugins[] | select(.name == $p) | .source.path' "$root/.agents/plugins/marketplace.json")
  want=$(cd "$root/$src/skills" && for d in */; do echo "$p:${d%/}"; done | sort)
  got=$(jq -r --arg p "$p:" '.skills[].name | select(startswith($p))' <<<"$skills" | sort)
  [ "$want" = "$got" ] || err "$p: Codex loaded skills [${got//$'\n'/ }], expected [${want//$'\n'/ }]"
done
jq -e '.errors | length == 0' <<<"$skills" >/dev/null || err "skill errors: $(jq -c .errors <<<"$skills")"

want=$(jq '[.hooks[][] | .hooks[]] | length' "$root/dnbg-workflow/hooks/codex-hooks.json")
got=$(jq '[.hooks[] | select(.pluginId == "dnbg-workflow@dnbg")] | length' <<<"$hooks")
[ "$want" = "$got" ] || err "dnbg-workflow: Codex loaded $got hooks, expected $want"
jq -e '(.warnings + .errors) | length == 0' <<<"$hooks" >/dev/null \
  || err "hook warnings or errors: $(jq -c '.warnings + .errors' <<<"$hooks")"
jq -e '[.hooks[] | select(.eventName == "sessionStart" or .eventName == "subagentStart")
        | .additionalContextLimit == 24000] | length > 0 and all' <<<"$hooks" >/dev/null \
  || err "a session-start or subagent-start hook lacks additionalContextLimit 24000"

[ "$fail" -eq 0 ] && echo "codex-check: plugins ${plugins//$'\n'/ } and $got hooks ok"
exit "$fail"
