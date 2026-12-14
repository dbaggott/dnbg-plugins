#!/usr/bin/env bash
# opencode's hook adapter. The wrapper in opencode/plugin.ts runs every hook
# opencode/hooks.json lists through it, with one JSON object on stdin:
#
#   opencode.sh check <name>    run the harness-neutral check checks/<name>.sh
#   opencode.sh run <script>    run a hook script
#
# Either way it first records that the hook ran, in the session's state
# directory (lib-harness.sh).
#
# The wrapper's input, every field a string and any of them absent:
#   event       pre-tool | session-start | subagent-start
#   tool        opencode's tool name
#   command     a shell call's command
#   file        a file edit's path, absolute; one per call, so a patch naming
#               several files is several calls
#   cwd         the session's directory
#   session_id  the session id
#   parent_id   the parent session's id, set only in a dispatched agent
#
# A check's input and exits are as adapters/claude.sh describes. A deny exits 2
# with the reason on stderr, which the wrapper throws as the tool's error. Any
# other exit is the check failing, which, like a crashed hook, does not block.

set -e
HOOKS=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../../scripts/lib-harness.sh
. "$HOOKS/../scripts/lib-harness.sh"

MODE=${1:-}; NAME=${2:-}
case "$MODE:$NAME" in
  check:*/*|run:*/*|check:|run:) echo "opencode.sh: bad hook name '$NAME'" >&2; exit 1 ;;
  check:*|run:*) ;;
  *) echo "usage: opencode.sh check <name> | opencode.sh run <script>" >&2; exit 1 ;;
esac

INPUT=$(cat)

if [ "$MODE" = run ]; then
  if command -v jq >/dev/null 2>&1; then
    harness_record_hook "$(printf '%s' "$INPUT" | jq -r '.session_id // empty' 2>/dev/null)" "${NAME%.sh}"
  fi
  printf '%s' "$INPUT" | "$HOOKS/$NAME"
  exit
fi

FIELDS=()
while IFS= read -r -d '' f; do FIELDS+=("$f"); done < <(printf '%s' "$INPUT" | jq -j '
  [.event, .tool, .command, .file, .cwd, .session_id]
  | map((. // "") | tostring + "\u0000") | add')
[ "${#FIELDS[@]}" -eq 6 ] || exit 1

DNBG_HOOK_EVENT=${FIELDS[0]}
DNBG_HOOK_CAPABILITY=
for capability in shell file-edit question notify; do
  case "|$(harness_tool "$capability" || true)|" in
    *"|${FIELDS[1]}|"*) DNBG_HOOK_CAPABILITY=$capability; break ;;
  esac
done
DNBG_HOOK_COMMAND=${FIELDS[2]}
DNBG_HOOK_FILE=${FIELDS[3]}
DNBG_HOOK_CWD=${FIELDS[4]}
DNBG_HOOK_SESSION=${FIELDS[5]}
DNBG_HOOK_PROMPT=
DNBG_HOOK_DISPATCHED=$(harness_hook_dispatched "$INPUT")
DNBG_HOOK_GROUP=$(harness_hook_group)
export DNBG_HOOK_EVENT DNBG_HOOK_CAPABILITY DNBG_HOOK_COMMAND DNBG_HOOK_FILE \
  DNBG_HOOK_CWD DNBG_HOOK_SESSION DNBG_HOOK_PROMPT DNBG_HOOK_DISPATCHED \
  DNBG_HOOK_GROUP

harness_record_hook "$DNBG_HOOK_SESSION" "$NAME"

STATUS=0
REASON=$("$HOOKS/checks/$NAME.sh") || STATUS=$?
case "$STATUS" in
  0) exit 0 ;;
  "$DNBG_DENY") printf '%s\n' "$REASON" >&2; exit 2 ;;
  *) exit 1 ;;
esac
