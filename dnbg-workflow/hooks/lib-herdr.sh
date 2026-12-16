#!/usr/bin/env bash
# The Herdr terminal a hook's agent runs in. Sourced, never executed.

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
# `<machine>/<terminal>`, have that machine's pids, so they are left out as the
# inbox core leaves them out.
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
