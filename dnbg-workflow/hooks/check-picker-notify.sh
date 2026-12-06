#!/usr/bin/env bash
# Hook on `PushNotification` and `AskUserQuestion`: block a picker that no
# `PushNotification` call precedes, as the always-on rule "Notify when the
# operator owes an action" asks for just before each picker.
#
# The state is one marker file per session, holding the `prompt_id` it was
# written under. A notification's PreToolUse writes it, a picker's PreToolUse
# allows only when it holds the current `prompt_id`, and an answered picker's
# PostToolUse deletes it, so one notification covers one picker. PostToolUse
# fires only on success, so a picker that failed, or that the operator declined,
# leaves the notification standing.
#
# A block writes the marker too, so the re-issued picker passes: a harness
# without `PushNotification` is blocked once per picker.
#
# Claude Code does not wait for a notification's hook before starting the
# picker's when both calls are in one message. The marker is there in time
# because the picker's hook was observed to start 0.8s later; a write that loses
# that race costs one re-issued picker.
#
# Only the notification's call is checked, never its result: by default the
# harness does not deliver one while the terminal is active, and that is wanted.
#
# Exit 0 = allow. Exit 2 = block; stderr is shown to the agent.

set -e

# `hook_event_name` is last because `$(…)` drops trailing empty lines, and it is
# the one field always present. `prompt_id` may be absent, which then compares
# as an empty string on both sides, so a notification counts across prompts.
FIELDS=$(jq -r '.agent_id // "", .session_id // "", .prompt_id // "", .tool_name // "", .hook_event_name // ""')
{ read -r AGENT_ID; read -r SESSION_ID; read -r PROMPT_ID; read -r TOOL; read -r EVENT; } <<<"$FIELDS"

# A dispatched subagent reports to its dispatcher, which the rule exempts.
[ -z "$AGENT_ID" ] || exit 0

[ -n "$SESSION_ID" ] && [ -n "${CLAUDE_PLUGIN_DATA:-}" ] || exit 0

MARKERS="$CLAUDE_PLUGIN_DATA/picker-notify"
MARKER="$MARKERS/$SESSION_ID"

# Renamed into place, so a picker's hook running at the same time never reads a
# half-written marker. The sweep comes last to keep the write fast.
write_marker() {
  mkdir -p "$MARKERS" &&
    printf '%s\n' "$PROMPT_ID" > "$MARKER.$$" &&
    mv -f "$MARKER.$$" "$MARKER" || return 1
  find "$MARKERS" -type f -mtime +3 -delete || true
}

case "$EVENT $TOOL" in
  "PreToolUse PushNotification") write_marker || true; exit 0 ;;
  "PostToolUse AskUserQuestion") rm -f "$MARKER"; exit 0 ;;
  "PreToolUse AskUserQuestion") ;;
  *) exit 0 ;;
esac

if [ -f "$MARKER" ] && [ "$(cat "$MARKER")" = "$PROMPT_ID" ]; then
  exit 0
fi

# Blocking without the marker in place would block every retry.
write_marker || exit 0

cat >&2 <<EOF
BLOCKED by dnbg-workflow:check-picker-notify — no \`PushNotification\` call since the operator's last prompt or
your last picker, which the always-on rule
"Notify when the operator owes an action" asks for.
Load \`PushNotification\` if it is deferred and call it, then ask again; if
this harness has no such tool, ask again and say so.
EOF
exit 2
