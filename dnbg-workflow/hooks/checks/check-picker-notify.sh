#!/usr/bin/env bash
# Check on the notify and question tools: deny a picker that no notification
# precedes, as the always-on rule "Notify when the operator owes an action"
# asks for just before each picker. It ships only on a harness with both tools
# (hook-list.json), since the check is the pairing of the two.
#
# The state is one marker file in the session's state directory
# (lib-harness.sh), holding the prompt id it was written under. A notification's
# pre-tool check writes it, a picker's pre-tool check allows only when it holds
# the current prompt id, and an answered picker's post-tool check deletes it, so
# one notification covers one picker. The post-tool event fires only on success,
# so a picker that failed, or that the operator declined, leaves the
# notification standing.
#
# A denial writes the marker too, so the re-issued picker passes: a session
# without the notify tool is denied once per picker.
#
# Claude Code does not wait for a notification's hook before starting the
# picker's when both calls are in one message. The marker is there in time
# because the picker's hook was observed to start 0.8s later; a write that loses
# that race costs one re-issued picker.
#
# Only the notification's call is checked, never its result: by default the
# harness does not deliver one while the terminal is active, and that is wanted.
#
# Input and exits are the hook adapters' (adapters/claude.sh): exit 0 allows,
# DNBG_DENY denies with the reason on stdout. An absent prompt id compares as
# an empty string on both sides, so a notification then counts across prompts.

set -e
# shellcheck source=../../scripts/lib-harness.sh
. "$(dirname "$0")/../../scripts/lib-harness.sh"

# A dispatched agent reports to its dispatcher, which the rule exempts.
[ "${DNBG_HOOK_DISPATCHED:-0}" = 0 ] || exit 0

STATE=$(harness_state_dir "${DNBG_HOOK_SESSION:-}") || exit 0
MARKER="$STATE/picker-notify"
PROMPT_ID=${DNBG_HOOK_PROMPT:-}

# Renamed into place, so a picker's check running at the same time never reads
# a half-written marker.
write_marker() {
  mkdir -p "$STATE" &&
    printf '%s\n' "$PROMPT_ID" > "$MARKER.$$" &&
    mv -f "$MARKER.$$" "$MARKER"
}

case "${DNBG_HOOK_EVENT:-} ${DNBG_HOOK_CAPABILITY:-}" in
  "pre-tool notify") write_marker || true; exit 0 ;;
  "post-tool question") rm -f "$MARKER"; exit 0 ;;
  "pre-tool question") ;;
  *) exit 0 ;;
esac

if [ -f "$MARKER" ] && [ "$(cat "$MARKER")" = "$PROMPT_ID" ]; then
  exit 0
fi

# Denying without the marker in place would deny every retry.
write_marker || exit 0

NOTIFY=$(harness_tool notify)
cat <<EOF
BLOCKED by dnbg-workflow:check-picker-notify — no \`$NOTIFY\` call since the operator's last prompt or
your last picker, which the always-on rule
"Notify when the operator owes an action" asks for.
Load \`$NOTIFY\` if it is deferred and call it, then ask again; if this
session has no such tool, ask again and say so.
EOF
exit "$DNBG_DENY"
