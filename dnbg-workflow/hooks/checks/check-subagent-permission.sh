#!/usr/bin/env bash
# Check on a shell call's permission prompt: deny one that a dispatched agent
# raised in a session told to skip permissions, once the operator has had two
# minutes to answer it. Claude Code still prompts there for a removal it finds
# dangerous and for a command it cannot parse, and its own two-minute limit
# leaves out an agent dispatched in the background
# (https://code.claude.com/docs/en/permission-modes).
#
# The prompt stays open and answerable during the wait, which the entry's
# timeout in hook-list.json has to outlast. The wait runs from when the prompt is
# raised, even behind another one, and nothing pauses it. The hook's input does
# not say whether the agent runs in the background or why Claude Code prompts, so
# a foreground agent's prompt and one from an operator's ask rule are denied too.
#
# Without an interactive session the harness denies the call itself or asks its
# host, so the check leaves the prompt to it.
#
# Input and exits are the hook adapters' (adapters/claude.sh): exit 0 leaves
# the prompt to the operator, DNBG_DENY denies with the reason on stdout.

set -e
# shellcheck source=../../scripts/lib-harness.sh
. "$(dirname "$0")/../../scripts/lib-harness.sh"

[ "${DNBG_HOOK_EVENT:-}" = permission ] || exit 0
[ "${DNBG_HOOK_DISPATCHED:-0}" = 1 ] || exit 0
[ "${DNBG_HOOK_SKIPS_PERMISSIONS:-0}" = 1 ] || exit 0
[ "${DNBG_HOOK_INTERACTIVE:-1}" = 1 ] || exit 0

sleep 120

cat <<'EOF'
BLOCKED by dnbg-workflow:check-subagent-permission — this command needed the
operator's approval, and nobody answered within two minutes. The harness does
not say why it asked. Go by which of these fits:

- The operator may want to approve this action, such as a push or a deploy. Don't
  look for another way to do it: leave it, and say so in your report.
- It deletes something. Name each path in full, with no variable, glob or
  command substitution, or leave files that are only clutter.
- It only reads, or does routine work, but is hard to parse. Split it into simple
  commands, without shell-specific expansions such as zsh's ${(f)VAR}, and put
  text that is data, such as a test or a script, in a file with the
  file-writing tool.
EOF
exit "$DNBG_DENY"
