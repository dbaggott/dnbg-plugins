#!/usr/bin/env bash
# Check before a shell call: deny `write-retrospective.sh`, in any of its forms, while
# the `retrospectives` option is off. Plugin options reach hooks only, so the
# script cannot check the setting itself, and an agent that misreads its state
# would otherwise write a file and post a `Usage:` comment that off rules out.
# `--retrospective` on mark-ready.sh and post-merge.sh only prints its prompt,
# and is let through.
#
# Input and exits are the hook adapters' (adapters/claude.sh): exit 0 allows,
# DNBG_DENY denies with the reason on stdout.

set -e
# shellcheck source=../lib.sh
. "$(dirname "$0")/../lib.sh"

option_on retrospectives && exit 0

[ "${DNBG_HOOK_CAPABILITY:-}" = shell ] || exit 0

CMD=${DNBG_HOOK_COMMAND:-}

# The skills run the script by a quoted path, so that is the word kept from
# masking. An interpreter in front of it is an invocation too.
invokes_command "$CMD" write-retrospective.sh \
  '((ba)?sh[[:space:]]+)?[^[:space:];&|()]*write-retrospective\.sh([[:space:];&|)]|$)' || exit 0

cat <<'EOF2'
BLOCKED by dnbg-workflow:check-retrospectives — retrospectives are off, so
`write-retrospective.sh` does not run in any form. Nothing in this shell call
ran.

Run the rest of the command again without the script, if there was a rest.
Then close out per `process-review`'s `references/retrospective.md`, "When a
retrospective is written", the Off branch: no file, no Usage comment.
EOF2
exit "$DNBG_DENY"
