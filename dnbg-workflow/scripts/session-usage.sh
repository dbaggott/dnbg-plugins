#!/usr/bin/env bash
# The usage of the calling agent's own run, for its retrospective at close-out.
#
#   session-usage.sh --nonce      prints a fresh nonce, usage-<16 hex>, and nothing else
#   session-usage.sh <nonce>      prints the usage of the transcript that holds it
#
# Run the two from two separate Bash calls, the second given the first's
# output. A running call is not in the transcript until it returns, so only the
# first call's output can be found by the second; and a dispatched agent sees
# its parent's session id, so the nonce, not the session id, is
# what tells the agent's own transcript from its parent's.
#
# The second call prints one result line, then exits 0:
#   result=OK scope=session agent=main requests=<n> input=<n> cache_write=<n> cache_read=<n> output=<n>
#   result=OK scope=self agent=<agentType> requests=<n> input=<n> cache_write=<n> cache_read=<n> output=<n>
#   result=UNKNOWN reason=no-session-id|no-transcript|no-nonce|no-match|ambiguous|parse
#
# The lines are the harness's reader's (lib-harness.sh,
# `harness_session_usage`). On Claude, `scope=session` is the nonce found in
# the session's main transcript, counting it and every subagent transcript
# under it, followed by one line per subagent, sorted by depth and then id:
#   child=<agentType> id=<agent id> depth=<spawnDepth> parent=<parentAgentId|session> requests=<n> input=<n> cache_write=<n> cache_read=<n> output=<n>
# `scope=self` is the nonce found in one subagent's transcript, counting that
# alone, with no child lines.
#
# `no-nonce` is an argument missing or not of the nonce's form; `no-match` no
# transcript holding it; `ambiguous` several; `parse` a transcript or metadata
# the reader cannot read. Every failure is UNKNOWN, never a guessed number.
set -euo pipefail

# shellcheck source=./lib-harness.sh
. "$(dirname "$0")/lib-harness.sh"

unknown() { echo "result=UNKNOWN reason=$1"; exit 0; }

if [ "${1:-}" = --nonce ]; then
  echo "usage-$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')"
  exit 0
fi

NONCE=${1:-}
[[ $NONCE =~ ^usage-[0-9a-f]{16}$ ]] || unknown no-nonce
[ -n "$HARNESS_SUPPORTED" ] || unknown no-session-id
harness_session_usage "$NONCE"
