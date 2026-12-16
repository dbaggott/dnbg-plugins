#!/usr/bin/env bash
# Pre-tool hook on Claude Code's question tool: writes the questions of the
# prompt it is about to show to the `inbox.prompt` label on the agent's Herdr
# terminal (dnbg-inbox/protocol/contract.md), since the screen shows them one at
# a time. Every call writes it, one with a single question included, so that the
# label is always the last prompt's.
#
# Input is the hook adapters' (adapters/claude.sh): DNBG_HOOK_QUESTIONS and
# DNBG_HOOK_GROUP. It ships only on Claude Code (hook-list.json), whose prompts
# alone the inbox fills in. It exits 0 whatever happens, so that the question is
# always asked.

[ "${DNBG_HOOK_DISPATCHED:-}" = 0 ] || exit 0
# shellcheck source=../lib-herdr.sh
. "$(dirname "$0")/../lib-herdr.sh"
herdr_terminal_of_group "${DNBG_HOOK_GROUP:-}" || exit 0

LABEL=$(jq -ce --argjson pid "$DNBG_HOOK_GROUP" '
  {version: 1, writer: "dnbg", pid: $pid, questions: map({
    text: .question,
    header: (.header // ""),
    options: [.options[].label],
    multiSelect: (.multiSelect // false),
    preview: any(.options[]; (.preview // "") != "")
  })}' <<<"${DNBG_HOOK_QUESTIONS:-}" 2>/dev/null) || exit 0
hc label --json -- "$TERMINAL" "inbox.prompt=$LABEL" >/dev/null 2>&1
exit 0
