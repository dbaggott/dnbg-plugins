#!/usr/bin/env bash
#
# Writes each harness's hook config from the one harness-neutral hook list,
# dnbg-workflow/hooks/hook-list.json. Each harness's emitter is a file of its
# own under hook-emitters/, so a port adds its emitter and edits nothing here.
#
#   scripts/dev/gen-hooks.sh            write every harness's config
#   scripts/dev/gen-hooks.sh --check    write nothing; exit 1 naming each
#                                       committed config that differs
#
# An emitter takes the list's path, prints the config, and with `--path` prints
# where the config goes, relative to the repo root.
#
# A list entry has an `event` (session-start, subagent-start, pre-tool,
# post-tool, turn-start, turn-end), a `timeout` in seconds, and either `check`, a
# harness-neutral check under hooks/checks/, or `run`, a hook script under
# hooks/. A tool event's entry names the `capabilities` it fires on (shell,
# file-edit, question, notify); an emitter leaves out an entry naming a
# capability its harness has no tool for. A session-start entry may name a
# `source`. An entry may name the `harnesses` it ships on, by their entry files'
# names, when its check has no use elsewhere; without the key it ships on all.

set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
list="$root/dnbg-workflow/hooks/hook-list.json"
check=
case "${1:-}" in
  --check) check=1 ;;
  '') ;;
  *) echo "usage: gen-hooks.sh [--check]" >&2; exit 2 ;;
esac

status=0
for emitter in "$root"/scripts/dev/hook-emitters/*.sh; do
  out="$root/$("$emitter" --path)"
  generated=$("$emitter" "$list")
  if [ -n "$check" ]; then
    if [ "$generated" != "$(cat "$out" 2>/dev/null)" ]; then
      echo "stale: ${out#"$root"/} (run scripts/dev/gen-hooks.sh)"
      status=1
    fi
  else
    printf '%s\n' "$generated" > "$out"
  fi
done
exit "$status"
