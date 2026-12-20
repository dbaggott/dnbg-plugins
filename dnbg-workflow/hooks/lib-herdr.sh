#!/usr/bin/env bash
# The Herdr terminal a hook's agent runs in, and the `crook` label dnbg writes
# on it (https://github.com/dbaggott/crook/blob/main/protocol/contract.md).
# Sourced, never executed.

# Sets TERMINAL to the address of the live Herdr terminal whose foreground
# process group, named by its leader's pid, is <group>, and TERMINAL_STATE to
# what `hc get --json` says of it. Returns 1 when there is none, when <group> is
# not a pid, or without `hc` and `jq`.
#
# <group> is DNBG_HOOK_GROUP, the group of the process that ran the hook. The
# terminal is not read from HC_TERMINAL_ID: a harness that runs every session's
# hooks in one shared server, as Codex's background daemon does, passes on the
# environment of the terminal that started the server, whatever session the hook
# belongs to. That server runs in a process group of its own, so its hooks find
# no terminal (decisions 292-D2 and 292-D3).
#
# The terminals `hc ls` lists for each machine added to this one, as
# `<machine>/<terminal>`, have that machine's pids, so they are left out as
# crook's core leaves them out.
herdr_terminal_of_group() {  # <group>
  local address
  case "${1:-}" in ''|0*|*[!0-9]*) return 1 ;; esac
  command -v hc >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || return 1
  while IFS= read -r address; do
    # shellcheck disable=SC2034  # read by the checks that source this
    TERMINAL_STATE=$(hc get --json -- "$address" 2>/dev/null \
      | jq -ec --argjson group "$1" 'select(.foreground.pid == $group)') \
      && { TERMINAL=$address; return 0; }
  done < <(hc ls --json 2>/dev/null | jq -r '
    [.machines[]?.name | select(type == "string") | . + "/"] as $remote
    | .terminals[]?.address | select(type == "string" and . != "")
    | select(. as $a | all($remote[]; . as $p | $a | startswith($p) | not))')
  return 1
}

# Reads the crook label in TERMINAL_STATE for the agent whose pid is <pid>,
# which every write then carries. With N the label's turn when the label is
# valid, otherwise 0, so that the count goes on across restarts in the same
# terminal: CROOK_TURN is N and CROOK_NEXT N+1. CROOK_OWN is true when the label
# is valid and <pid>'s; then CROOK_ENDED says whether turn N has ended and
# CROOK_ASKS holds its asks. A label that is another agent's, or not valid,
# reads as an ended turn with no asks, since this agent cannot end that turn.
# Returns 1 when TERMINAL_STATE cannot be read.
crook_read() {  # <pid>
  local state
  state=$(jq -er --argjson pid "$1" '
    (.labels.crook // "" | fromjson? // {})
    | if type == "object" and .version == 4 and (.writer | type) == "string" and .writer != ""
         and (.asks | type) == "array" and (.ended | type) == "boolean" and (.turn | type) == "number"
         and .turn >= 0 and .turn < 9007199254740991 and .turn == (.turn | floor)
      then (.pid == $pid) as $own
        | "\(.turn | floor) \($own) \(.ended or ($own | not))\n\(if $own then .asks else [] end | tojson)"
      else "0 false true\n[]" end' <<<"$TERMINAL_STATE") || return 1
  # shellcheck disable=SC2034  # read by the checks that source this
  { read -r CROOK_TURN CROOK_OWN CROOK_ENDED; IFS= read -r CROOK_ASKS; } <<<"$state"
  # shellcheck disable=SC2034
  CROOK_NEXT=$((CROOK_TURN + 1)) CROOK_PID=$1
}

# Writes the whole crook label on TERMINAL, for the pid crook_read was given:
# turn <turn>, ended or not, its asks, and the prompt when one is given,
# stamped with the time of the write.
crook_write() {  # <turn> <ended> <asks> [<prompt>]
  hc label --json -- "$TERMINAL" \
    "crook=$(jq -cn --argjson pid "$CROOK_PID" --argjson turn "$1" --argjson ended "$2" --argjson asks "$3" \
      --argjson prompt "${4:-null}" \
      '{version: 4, writer: "dnbg", time: (now * 1000 | floor), pid: $pid, turn: $turn, ended: $ended, asks: $asks}
       + (if $prompt == null then {} else {prompt: $prompt} end)')" \
    >/dev/null 2>&1
}
