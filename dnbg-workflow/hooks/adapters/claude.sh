#!/usr/bin/env bash
# Claude Code's hook adapter. hooks.json, generated from hook-list.json, runs
# every dnbg hook through it:
#
#   claude.sh check <name>    run the harness-neutral check checks/<name>.sh
#   claude.sh run <script>    run a hook script with this hook's stdin
#
# Either way it first records that the hook ran, in the session's state
# directory (lib-harness.sh).
#
# A check reads its input from DNBG_HOOK_* variables, which this adapter fills
# from Claude's stdin:
#   DNBG_HOOK_EVENT       pre-tool | post-tool | turn-start | turn-end |
#                         turn-fail | session-start
#   DNBG_HOOK_CAPABILITY  shell | file-edit | question | notify
#   DNBG_HOOK_COMMAND     a shell call's command
#   DNBG_HOOK_FILE        a file edit's path
#   DNBG_HOOK_QUESTIONS   a question call's questions, as the JSON array the
#                         tool takes
#   DNBG_HOOK_CALL        a tool call's id, which the harness gives it
#   DNBG_HOOK_CWD         the session's working directory
#   DNBG_HOOK_SESSION     the session id
#   DNBG_HOOK_PROMPT      the id of the operator's prompt this call answers
#   DNBG_HOOK_DISPATCHED  1 in a dispatched agent, else 0
#   DNBG_HOOK_MESSAGE     at turn-end, the turn's final message, as markdown;
#                         at turn-fail, the error as the harness showed it
#   DNBG_HOOK_ERROR       at turn-fail, the kind of the error, such as
#                         rate_limit at the account's usage limit
#   DNBG_HOOK_SOURCE      at session-start, how the session started: startup,
#                         resume, clear, compact or fork
#   DNBG_HOOK_GROUP       the process group of the process that ran the hook,
#                         this adapter's parent: the harness's own, or that of
#                         a server it shares between sessions
# and exits 0 to allow, or DNBG_DENY (lib-harness.sh) with the reason on stdout
# to deny.
# Claude blocks on exit 2 with the reason on stderr. Any other exit is the
# check failing, which, like a crashed hook, does not block.

set -e
HOOKS=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../../scripts/lib-harness.sh
. "$HOOKS/../scripts/lib-harness.sh"

MODE=${1:-}; NAME=${2:-}
case "$MODE:$NAME" in
  check:*/*|run:*/*|check:|run:) echo "claude.sh: bad hook name '$NAME'" >&2; exit 1 ;;
  check:*|run:*) ;;
  *) echo "usage: claude.sh check <name> | claude.sh run <script>" >&2; exit 1 ;;
esac

INPUT=$(cat)

if [ "$MODE" = run ]; then
  # The script's own preflight reports a missing jq, so its absence only skips
  # the record here.
  if command -v jq >/dev/null 2>&1; then
    harness_record_hook "$(printf '%s' "$INPUT" | jq -r '.session_id // empty' 2>/dev/null)" "${NAME%.sh}"
  fi
  printf '%s' "$INPUT" | "$HOOKS/$NAME"
  exit
fi

# One jq call, its fields NUL-separated, since a command can hold newlines.
FIELDS=()
while IFS= read -r -d '' f; do FIELDS+=("$f"); done < <(printf '%s' "$INPUT" | jq -j '
  [.hook_event_name, .tool_name, .tool_input.command,
   (.tool_input.file_path // .tool_input.notebook_path),
   .cwd, .session_id, .prompt_id, .last_assistant_message, .source,
   .tool_input.questions, .tool_use_id, .error]
  | map((. // "") | tostring + "\u0000") | add')
[ "${#FIELDS[@]}" -eq 12 ] || exit 1

case "${FIELDS[0]}" in
  PreToolUse) DNBG_HOOK_EVENT=pre-tool ;;
  PostToolUse) DNBG_HOOK_EVENT=post-tool ;;
  UserPromptSubmit) DNBG_HOOK_EVENT=turn-start ;;
  Stop) DNBG_HOOK_EVENT=turn-end ;;
  StopFailure) DNBG_HOOK_EVENT=turn-fail ;;
  SessionStart) DNBG_HOOK_EVENT=session-start ;;
  *) DNBG_HOOK_EVENT= ;;
esac
DNBG_HOOK_CAPABILITY=
for capability in shell file-edit question notify; do
  case "|$(harness_tool "$capability")|" in
    *"|${FIELDS[1]}|"*) DNBG_HOOK_CAPABILITY=$capability; break ;;
  esac
done
DNBG_HOOK_COMMAND=${FIELDS[2]}
DNBG_HOOK_FILE=${FIELDS[3]}
DNBG_HOOK_CWD=${FIELDS[4]}
DNBG_HOOK_SESSION=${FIELDS[5]}
DNBG_HOOK_PROMPT=${FIELDS[6]}
DNBG_HOOK_MESSAGE=${FIELDS[7]}
DNBG_HOOK_SOURCE=${FIELDS[8]}
DNBG_HOOK_QUESTIONS=${FIELDS[9]}
DNBG_HOOK_CALL=${FIELDS[10]}
DNBG_HOOK_ERROR=${FIELDS[11]}
DNBG_HOOK_DISPATCHED=$(harness_hook_dispatched "$INPUT")
DNBG_HOOK_GROUP=$(harness_hook_group)
export DNBG_HOOK_EVENT DNBG_HOOK_CAPABILITY DNBG_HOOK_COMMAND DNBG_HOOK_FILE \
  DNBG_HOOK_CWD DNBG_HOOK_SESSION DNBG_HOOK_PROMPT DNBG_HOOK_DISPATCHED \
  DNBG_HOOK_MESSAGE DNBG_HOOK_SOURCE DNBG_HOOK_QUESTIONS DNBG_HOOK_CALL \
  DNBG_HOOK_GROUP DNBG_HOOK_ERROR

harness_record_hook "$DNBG_HOOK_SESSION" "$NAME"

STATUS=0
REASON=$("$HOOKS/checks/$NAME.sh") || STATUS=$?
case "$STATUS" in
  0) exit 0 ;;
  "$DNBG_DENY") printf '%s\n' "$REASON" >&2; exit 2 ;;
  *) exit 1 ;;
esac
