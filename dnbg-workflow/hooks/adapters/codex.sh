#!/usr/bin/env bash
# Codex's hook adapter. codex-hooks.json, generated from hook-list.json and named
# by the Codex manifest, runs every dnbg hook through it:
#
#   codex.sh check <name>    run the harness-neutral check checks/<name>.sh
#   codex.sh run <script>    run a hook script with this hook's stdin
#
# Either way it first records that the hook ran, in the session's state
# directory (lib-harness.sh). A check reads the DNBG_HOOK_* variables
# hooks/adapters/claude.sh documents, filled here from Codex's stdin, whose
# shape is Claude's: Codex blocks on exit 2 with the reason on stderr, and reads
# a session-start script's output as Claude does. Any other exit is the check
# failing, which Codex shows as a failed hook and does not block. Its turn and
# session events are Claude's too (observed on 0.177.4): UserPromptSubmit at a
# turn start, Stop at a turn end with `last_assistant_message`, and SessionStart
# with a `source` of startup (a new session, `/new` included), clear, resume,
# compact or fork. A dispatched agent fires SubagentStart and SubagentStop
# instead, so these are always the main session's.
#
# Two inputs differ from Claude's. An `apply_patch` edit's `tool_input.command`
# is the patch, which names each file it touches on a `*** Add File:`,
# `*** Update File:`, `*** Delete File:` or `*** Move to:` line, relative to the
# session's directory; the check runs once per file, and the first deny blocks
# the patch. And the shell hook that records a call, `record-call`, records it
# under its `tool_use_id` in place of its command: the call's commands see that
# id as CODEX_TOOL_CALL_ID, and cannot read their command back (harness/codex.sh,
# `harness_call_shell`).

set -e
HOOKS=$(cd "$(dirname "$0")/.." && pwd)
# shellcheck source=../../scripts/lib-harness.sh
. "$HOOKS/../scripts/lib-harness.sh"

MODE=${1:-}; NAME=${2:-}
case "$MODE:$NAME" in
  check:*/*|run:*/*|check:|run:) echo "codex.sh: bad hook name '$NAME'" >&2; exit 1 ;;
  check:*|run:*) ;;
  *) echo "usage: codex.sh check <name> | codex.sh run <script>" >&2; exit 1 ;;
esac

# Under any other harness the checks would read Codex's input with that one's
# tool names and identities, and let every call through. That happens when the
# copy sits where no harness_install_patterns line of Codex's matches, so each
# check on a tool call denies, saying where the copy is and how to fix it, and
# the rules' entry says so once per session. A check at a turn or session event
# does nothing: a deny there would refuse the operator's prompt or keep the
# turn from ending.
if [ "$HARNESS" != codex ]; then
  COPY=$(cd "$HOOKS/.." && pwd -P)
  FIX="Install it with \`codex plugin add\`, or, to run it from a repo checkout, set DNBG_HARNESS=codex."
  case "$MODE:$NAME" in
    check:*)
      case "$(jq -r '.hook_event_name // empty' 2>/dev/null)" in
        UserPromptSubmit|Stop|SessionStart) exit 0 ;;
      esac
      echo "dnbg-workflow at $COPY is not where Codex installs plugins, so it reads as $HARNESS's copy and its $NAME check cannot run; this call is blocked rather than let through unchecked. $FIX" >&2
      exit 2 ;;
    run:inject-rules.sh|run:inject-rules-subagent.sh)
      printf '%s\n' "## dnbg-workflow: enforcement is INACTIVE (this copy is not Codex's install)" "" \
        "dnbg-workflow at \`$COPY\` is not where Codex installs plugins, so its hooks read as $HARNESS's: the always-on rules and this harness's capability block were not loaded, and every shell command and file edit is blocked, each with this reason. $FIX" ;;
  esac
  exit 0
fi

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
  [.hook_event_name, .tool_name, .tool_input.command, .cwd, .session_id, .tool_use_id,
   .last_assistant_message, .source]
  | map((. // "") | tostring + "\u0000") | add')
[ "${#FIELDS[@]}" -eq 8 ] || exit 1

case "${FIELDS[0]}" in
  PreToolUse) DNBG_HOOK_EVENT=pre-tool ;;
  PostToolUse) DNBG_HOOK_EVENT=post-tool ;;
  UserPromptSubmit) DNBG_HOOK_EVENT=turn-start ;;
  # A turn that ends on Codex's question tool has no final message: it declared
  # nothing, which is not a declaration that nothing is owed.
  Stop) if [ -n "${FIELDS[6]}" ]; then DNBG_HOOK_EVENT=turn-end; else DNBG_HOOK_EVENT=; fi ;;
  SessionStart) DNBG_HOOK_EVENT=session-start ;;
  *) DNBG_HOOK_EVENT= ;;
esac
DNBG_HOOK_CAPABILITY=
for capability in shell file-edit question notify; do
  tools=$(harness_tool "$capability") && [ -n "${FIELDS[1]}" ] || continue
  case "|$tools|" in
    *"|${FIELDS[1]}|"*) DNBG_HOOK_CAPABILITY=$capability; break ;;
  esac
done
DNBG_HOOK_COMMAND=
DNBG_HOOK_FILE=
DNBG_HOOK_CWD=${FIELDS[3]}
DNBG_HOOK_SESSION=${FIELDS[4]}
DNBG_HOOK_PROMPT=
DNBG_HOOK_MESSAGE=${FIELDS[6]}
DNBG_HOOK_SOURCE=${FIELDS[7]}
DNBG_HOOK_DISPATCHED=$(harness_hook_dispatched "$INPUT")
DNBG_HOOK_GROUP=$(harness_hook_group)
export DNBG_HOOK_EVENT DNBG_HOOK_CAPABILITY DNBG_HOOK_COMMAND DNBG_HOOK_FILE \
  DNBG_HOOK_CWD DNBG_HOOK_SESSION DNBG_HOOK_PROMPT DNBG_HOOK_DISPATCHED \
  DNBG_HOOK_MESSAGE DNBG_HOOK_SOURCE DNBG_HOOK_GROUP

harness_record_hook "$DNBG_HOOK_SESSION" "$NAME"

# Runs the check, exiting with Codex's verdict on a deny or a failure.
run_check() {
  local status=0 reason
  reason=$("$HOOKS/checks/$NAME.sh") || status=$?
  case "$status" in
    0) return 0 ;;
    "$DNBG_DENY") printf '%s\n' "$reason" >&2; exit 2 ;;
    *) exit 1 ;;
  esac
}

case "$DNBG_HOOK_CAPABILITY" in
  shell)
    if [ "$NAME" = record-call ]; then
      DNBG_HOOK_COMMAND=${FIELDS[5]}
    else
      DNBG_HOOK_COMMAND=${FIELDS[2]}
    fi
    run_check
    ;;
  file-edit)
    while IFS= read -r path; do
      [ -n "$path" ] || continue
      case "$path" in
        /*) DNBG_HOOK_FILE=$path ;;
        *) DNBG_HOOK_FILE=$DNBG_HOOK_CWD/$path ;;
      esac
      export DNBG_HOOK_FILE
      run_check
    done < <(printf '%s\n' "${FIELDS[2]}" | sed -n -E 's/^\*\*\* (Add File|Update File|Delete File|Move to): (.*)$/\2/p')
    ;;
  *) run_check ;;
esac
exit 0
