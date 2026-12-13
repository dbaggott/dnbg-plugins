#!/usr/bin/env bash
# The size of the context the last request sent: this session's, for the
# orchestrator's restart trigger and a main-session author's handoff, or one
# subagent's, for the orchestrator's handoff decision on an author it dispatched.
#
#   context-size.sh [--agent=<id>]
#
# Prints exactly one line, then exits 0:
#   result=OK tokens=<n>
#   result=UNKNOWN reason=no-session-id|no-transcript|no-usage|parse
# A bad argument prints `result=ERROR reason=bad-args` and exits 2.
#
# The number is the harness's reader's (lib-harness.sh, `harness_context_size`):
# on Claude, the tokens the last request sent, from the session's transcript.
# Any failure is UNKNOWN, never a guessed number: `no-session-id` no session id,
# `no-transcript` no transcript for it, `no-usage` no usage entry in it, `parse`
# an entry the reader cannot read.
#
# A subagent sees its parent's session ID, so run from one without `--agent`
# this reports the main session's size, not its own. `<id>` is the agent id the
# harness returned on dispatch.
set -euo pipefail

unknown() { echo "result=UNKNOWN reason=$1"; exit 0; }
bad_args() { echo "result=ERROR reason=bad-args"; echo "context-size.sh: $1" >&2; exit 2; }

AGENT=
for arg in "$@"; do
  case "$arg" in
    --agent=*) AGENT=${arg#--agent=} ;;
    *) bad_args "unknown argument: $arg" ;;
  esac
done
if [ "$#" -gt 0 ] && [ -z "$AGENT" ]; then bad_args "--agent needs an id"; fi

# shellcheck source=./lib-harness.sh
. "$(dirname "$0")/lib-harness.sh"
if [ -n "$AGENT" ] && [ -n "$HARNESS_SUPPORTED" ]; then
  SHAPE=$(harness_agent_id "$AGENT") || bad_args "an agent id is $SHAPE: $AGENT"
fi
[ -n "$HARNESS_SUPPORTED" ] || unknown no-session-id
harness_context_size "$AGENT"
