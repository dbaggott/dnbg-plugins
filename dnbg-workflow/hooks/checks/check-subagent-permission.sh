#!/usr/bin/env bash
# Check on a shell call's permission prompt: deny one that a dispatched agent
# raised in a session told to skip permissions, once the operator has had two
# minutes to answer it. Claude Code still prompts there for a removal it finds
# dangerous and for a command it cannot parse, and its own two-minute limit
# leaves out an agent dispatched in the background
# (https://code.claude.com/docs/en/permission-modes).
#
# The prompt stays open and answerable during the wait, which the entry's
# timeout in hook-list.json has to outlast.
#
# Input and exits are the hook adapters' (adapters/claude.sh): exit 0 leaves
# the prompt to the operator, DNBG_DENY denies with the reason on stdout.

set -e
# shellcheck source=../../scripts/lib-harness.sh
. "$(dirname "$0")/../../scripts/lib-harness.sh"

[ "${DNBG_HOOK_EVENT:-}" = permission ] || exit 0
[ "${DNBG_HOOK_DISPATCHED:-0}" = 1 ] || exit 0
[ "${DNBG_HOOK_SKIPS_PERMISSIONS:-0}" = 1 ] || exit 0

sleep 120

cat <<'EOF'
BLOCKED by dnbg-workflow:check-subagent-permission — this command needed the
operator's approval, and nobody answered within two minutes. The harness either
saw a dangerous removal in it or could not parse it well enough to rule one out.

Don't send it again unchanged. Split it into simple commands, without
shell-specific expansions such as zsh's ${(f)VAR}. To delete something, name
each path in full, with no variable, glob or command substitution; leave files
that are only clutter. Put text that is data, such as a test or a script, in a
file with the file-writing tool. If the work can't be done without this
command, say so in your report.
EOF
exit "$DNBG_DENY"
