#!/usr/bin/env bash
# Pre-tool hook on a question tool whose prompt the inbox can fill in: writes
# the questions of the prompt it is about to show, and the call's id, to the
# `inbox.prompt` label on the agent's Herdr terminal
# (https://github.com/dbaggott/crook/blob/main/protocol/contract.md), since
# the screen shows them one at a time.
# Every call writes it, one with a single question included, so that the label
# is always the last prompt's.
#
# Input is the hook adapters' (adapters/claude.sh): DNBG_HOOK_QUESTIONS,
# DNBG_HOOK_CALL and DNBG_HOOK_GROUP. It ships where a harness has a
# fillable-question tool (hook-list.json). It exits 0 whatever happens, so that
# the question is always asked.

[ "${DNBG_HOOK_DISPATCHED:-}" = 0 ] || exit 0
# shellcheck source=../lib-herdr.sh
. "$(dirname "$0")/../lib-herdr.sh"
herdr_terminal_of_group "${DNBG_HOOK_GROUP:-}" || exit 0

LABEL=$(jq -ce --argjson pid "$DNBG_HOOK_GROUP" --arg id "${DNBG_HOOK_CALL:-}" '
  if ($id | test("^[A-Za-z0-9._-]{1,64}$")) | not then error("no call id") else . end
  | {version: 1, writer: "dnbg", pid: $pid, id: $id, questions: map({
    text: .question,
    header: (.header // ""),
    options: [.options[].label],
    multiSelect: (.multiSelect // false),
    preview: any(.options[]; (.preview // "") != "")
  })}' <<<"${DNBG_HOOK_QUESTIONS:-}" 2>/dev/null) || exit 0
hc label --json -- "$TERMINAL" "inbox.prompt=$LABEL" >/dev/null 2>&1
exit 0
