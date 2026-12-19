#!/usr/bin/env bash
# Pre-tool hook on a question tool whose prompt crook can fill in: writes the
# questions of the prompt it is about to show, and the call's id, as the
# `prompt` of the `crook` label on the agent's Herdr terminal
# (https://github.com/dbaggott/crook/blob/main/protocol/contract.md), since
# the screen shows them one at a time. It writes the label back as it stands
# with the prompt, or, when the label is not the agent's own, as a turn start
# would (lib-herdr.sh). Every call writes it, one with a single question
# included, so that the label always holds the turn's last prompt.
#
# Input is the hook adapters' (adapters/claude.sh): DNBG_HOOK_QUESTIONS,
# DNBG_HOOK_CALL and DNBG_HOOK_GROUP. It ships where a harness has a
# fillable-question tool (hook-list.json). It exits 0 whatever happens, so that
# the question is always asked.

[ "${DNBG_HOOK_DISPATCHED:-}" = 0 ] || exit 0
# shellcheck source=../lib-herdr.sh
. "$(dirname "$0")/../lib-herdr.sh"
herdr_terminal_of_group "${DNBG_HOOK_GROUP:-}" || exit 0

PROMPT=$(jq -ce --arg id "${DNBG_HOOK_CALL:-}" '
  if ($id | test("^[A-Za-z0-9._-]{1,64}$")) | not then error("no call id") else . end
  | {id: $id, questions: map({
    text: .question,
    header: (.header // ""),
    options: [.options[].label],
    multiSelect: (.multiSelect // false),
    preview: any(.options[]; (.preview // "") != "")
  })}' <<<"${DNBG_HOOK_QUESTIONS:-}" 2>/dev/null) || exit 0
crook_read "$DNBG_HOOK_GROUP" || exit 0
if [ "$CROOK_OWN" = true ]; then
  crook_write "$CROOK_TURN" "$CROOK_ENDED" "$CROOK_ASKS" "$PROMPT"
else
  crook_write "$CROOK_NEXT" false '[]' "$PROMPT"
fi
exit 0
