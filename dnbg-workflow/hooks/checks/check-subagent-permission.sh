#!/usr/bin/env bash
# Check on a shell call's permission prompt: deny one that a dispatched agent
# raised in a session told to skip permissions. Claude Code still prompts there,
# as for a removal it finds dangerous or a command it cannot parse, and the
# prompt of an agent in the background waits with no time limit
# (https://code.claude.com/docs/en/permission-modes).
#
# The check cannot give the operator time to answer first: Claude Code shows a
# background agent's prompt only once its hooks have ended (observed on
# 2.1.357). The hook's input does not say whether the agent is in the background
# or why Claude Code prompts, so a foreground agent's prompt and one from an
# operator's ask rule are denied too.
#
# Input and exits are the hook adapters' (adapters/claude.sh): exit 0 leaves
# the prompt to the operator, DNBG_DENY denies with the reason on stdout.

set -e
# shellcheck source=../../scripts/lib-harness.sh
. "$(dirname "$0")/../../scripts/lib-harness.sh"

[ "${DNBG_HOOK_EVENT:-}" = permission ] || exit 0
[ "${DNBG_HOOK_DISPATCHED:-0}" = 1 ] || exit 0
[ "${DNBG_HOOK_SKIPS_PERMISSIONS:-0}" = 1 ] || exit 0

cat <<'EOF'
BLOCKED by dnbg-workflow:check-subagent-permission — the harness wanted the
operator's approval for this command, and a subagent's is denied without asking
them. The harness does not say why it wanted it. Go by which of these fits:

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
