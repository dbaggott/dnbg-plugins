#!/usr/bin/env bash
# Check before a shell call that always allows: it records the call's command as
# one unclaimed run, which the entry scripts claim to prove the hooks are live
# (lib-harness.sh, `harness_hooks_live`). Exactly one hook records each shell
# call, so one call leaves one run.
#
# Input and exits are the hook adapters' (adapters/claude.sh).

# shellcheck source=../../scripts/lib-harness.sh
. "$(dirname "$0")/../../scripts/lib-harness.sh"

[ "${DNBG_HOOK_EVENT:-} ${DNBG_HOOK_CAPABILITY:-}" = "pre-tool shell" ] || exit 0
harness_record_call "${DNBG_HOOK_SESSION:-}" "${DNBG_HOOK_COMMAND:-}"
exit 0
