#!/usr/bin/env bash
# What dnbg needs set in Codex's own config, read and written through Codex's
# app server, so Codex's own writer formats its config.toml (D5).
#
#   codex-config.sh hooks     the trust of dnbg-workflow's hooks
#   codex-config.sh trust     trust each of them Codex does not
#   codex-config.sh sandbox   make `danger-full-access` Codex's default sandbox
#
# Each prints exactly one line, then exits 0:
#   hooks:    result=OK untrusted=<n> disabled=<n> hooks=<n>
#   trust:    result=OK trusted=<n>
#   sandbox:  result=OK
#   any:      result=ERROR reason=<no-codex|no-jq|no-answer|sandboxed|bad-args|internal> [detail=<text>]
#
# The hooks are those of this copy's own install, `dnbg-workflow@<marketplace>`,
# the marketplace read from the copy's path in Codex's plugin cache
# (<CODEX_HOME>/plugins/cache/<marketplace>/dnbg-workflow/<version>); a copy
# elsewhere, such as a repo checkout, reads as marketplace `dnbg`. The app server
# answers in well under a second (observed 0.3 s), so each request waits at most
# 8 s, below the 10 s a session-start hook has to run this through setup-check.sh.
#
# A plugin hook's trust is the hash of its declaration plus a hash of every file
# in the installed plugin, which `hooks/list` reports as `currentHash`,
# `<declaration>/<content>`; trusting one writes those two halves into
# `hooks.state."<key>"`, as Codex's own trust prompt does. So every dnbg update,
# which changes the plugin's files, leaves every hook `modified` until this runs
# again. `untrusted` counts the dnbg hooks in any state but `trusted`;
# `disabled` those the operator turned off, which trusting leaves off: Codex's
# upsert merges into a hook's existing state.
# Codex's sandbox refuses to start the app server (201-D1), so a command in it
# reads `sandboxed`.
set -euo pipefail

say() { echo "$1"; exit 0; }
trap 'say "result=ERROR reason=internal detail=line $LINENO"' ERR

case "${1:-}:$#" in
  hooks:1|trust:1|sandbox:1) ;;
  *) say "result=ERROR reason=bad-args" ;;
esac
[ -z "${CODEX_SANDBOX:-}" ] || say "result=ERROR reason=sandboxed"
command -v codex >/dev/null 2>&1 || say "result=ERROR reason=no-codex"
command -v jq >/dev/null 2>&1 || say "result=ERROR reason=no-jq"

WORKFLOW=$(cd "$(dirname "$0")/.." && pwd -P)
MARKETPLACE=dnbg
if [ "$(basename "$(dirname "$WORKFLOW")")" = dnbg-workflow ] \
   && [ "$(basename "$(dirname "$(dirname "$(dirname "$WORKFLOW")")")")" = cache ]; then
  MARKETPLACE=$(basename "$(dirname "$(dirname "$WORKFLOW")")")
fi

coproc APP { exec codex app-server 2>/dev/null; }
trap 'kill "$APP_PID" 2>/dev/null || true' EXIT

send() { printf '%s\n' "$1" >&"${APP[1]}"; }
# The response to request <id>, skipping the notifications the server sends.
recv() {  # <id>
  local line
  while IFS= read -r -t 8 line <&"${APP[0]}"; do
    [ "$(jq -r '.id // empty' <<<"$line" 2>/dev/null)" = "$1" ] && { printf '%s\n' "$line"; return 0; }
  done
  return 1
}
# Sets RESULT to request <id>'s result, or ends on the ERROR line naming what
# went wrong.
call() {  # <id> <method> <params-json>
  local reply
  send "$(jq -n -c --argjson id "$1" --arg m "$2" --argjson p "$3" '{jsonrpc: "2.0", id: $id, method: $m, params: $p}')"
  reply=$(recv "$1") || say "result=ERROR reason=no-answer detail=$2"
  RESULT=$(jq -c -e '.result' <<<"$reply" 2>/dev/null) \
    || say "result=ERROR reason=no-answer detail=$2: $(jq -r '.error.message // "no result"' <<<"$reply" | tr '\n' ' ')"
}

call 1 initialize '{"clientInfo":{"name":"dnbg-codex-config","version":"1"}}'
send '{"jsonrpc":"2.0","method":"initialized"}'

if [ "$1" = sandbox ]; then
  call 2 config/batchWrite '{"edits":[{"keyPath":"sandbox_mode","value":"danger-full-access","mergeStrategy":"replace"}]}'
  say "result=OK"
fi

call 2 hooks/list "$(jq -n -c --arg c "$PWD" '{cwds: [$c]}')"
HOOKS=$(jq -c --arg p "dnbg-workflow@$MARKETPLACE" \
  '[.data[]?.hooks[]? | select(.pluginId == $p)] | unique_by(.key)' <<<"$RESULT")

if [ "$1" = hooks ]; then
  say "$(jq -r '"result=OK untrusted=\(map(select(.trustStatus != "trusted")) | length) disabled=\(map(select(.enabled == false)) | length) hooks=\(length)"' <<<"$HOOKS")"
fi

STATE=$(jq -c '[.[] | select(.trustStatus != "trusted" and (.currentHash | type) == "string")
  | {(.key): ({trusted_hash: (.currentHash | split("/")[0])}
             + (.currentHash | split("/") | if length > 1 then {trusted_content_hash: .[1]} else {} end))}]
  | add // {}' <<<"$HOOKS")
COUNT=$(jq 'length' <<<"$STATE")
if [ "$COUNT" -gt 0 ]; then
  call 3 config/batchWrite "$(jq -n -c --argjson v "$STATE" '{edits: [{keyPath: "hooks.state", value: $v, mergeStrategy: "upsert"}]}')"
fi
say "result=OK trusted=$COUNT"
