#!/usr/bin/env bash
# The tab a queue runs in: run-queue.sh, then a shell under what it logged.
#
#   run-queue-tab.sh <run-queue.sh's arguments>
#
# However the queue ends, killed or stopped with Ctrl-C included, this prints how
# to go on, tells the terminal that launched it, and becomes the user's shell. The
# space the tab is in is named after this script's folder, so that shell starts
# there too.
#
# The launching terminal refuses a message while it shows a question, so sending
# goes on in the background, every INTERVAL seconds (default 60) for SEND_MAX
# tries (default 1440), or until that terminal is gone.
set -uo pipefail

INTERVAL=${INTERVAL:-60}
SEND_MAX=${SEND_MAX:-1440}
HERE="$(cd "$(dirname "$0")" && pwd)"
ME="${HC_TERMINAL_ID:-}"

tell() {  # <terminal> <text>
  local rc i
  for ((i = 0; i < SEND_MAX; i++)); do
    rc=0; hc send "$1" "$2" || rc=$?
    # 3: no such terminal. 11: its program has ended.
    case "$rc" in 0|3|11) return ;; esac
    sleep "$INTERVAL"
  done
}

# Read before the queue runs: an `hc` that is down can be why it stops.
LAUNCHER=""
[ -z "$ME" ] || LAUNCHER=$(hc get --json "$ME" 2>/dev/null | jq -r '.parent // empty' 2>/dev/null)

# A handler rather than '' so that the queue itself still stops on Ctrl-C.
trap : INT
RC=0; "$HERE/run-queue.sh" "$@" || RC=$?

if [ "$RC" = 0 ]; then
  TEXT="The queue in terminal $ME is done: every issue is closed."
  printf '\nEvery issue is closed. You can close this tab.\n\n'
else
  TEXT="The queue in terminal $ME stopped before every issue was closed. \`hc read $ME\` shows why."
  printf '\nThe queue stopped before every issue was closed (exit %s). To go on from here, run:\n\n  exec' "$RC"
  printf ' %q' "$HERE/run-queue-tab.sh" "$@"
  printf '\n\n'
fi

[ -z "$LAUNCHER" ] || tell "$LAUNCHER" "$TEXT" </dev/null >/dev/null 2>&1 &

exec "${SHELL:-/bin/bash}" -l
