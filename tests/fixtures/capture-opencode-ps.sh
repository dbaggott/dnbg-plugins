#!/usr/bin/env bash
# Record what `ps` shows of the call's shell and its parent on opencode, as the
# fixture for opencode's liveness entry (harness/opencode.sh).
#
#   capture-opencode-ps.sh [<arg>...]
#
# Have an opencode agent run it as a shell call of its own, alone, so the
# shell execs it as it does an entry script. Writes
# tests/fixtures/harness/opencode-ps.txt: a comment naming the opencode version
# and date, then two lines, the call shell's `ps -ww -o command=` and its
# parent's, with the home directory written /Users/someone, and prints the
# fixture with DNBG_CALL_COMMAND, which tests/lib-harness-opencode.bats pins.
set -euo pipefail

OUT="$(cd "$(dirname "$0")" && pwd)/harness/opencode-ps.txt"
pid=$$
while :; do
  ppid=$(ps -o ppid= -p "$pid" | tr -d ' ')
  [ "$ppid" -gt 1 ] || { echo "no opencode-pty ancestor: run this from an opencode shell call" >&2; exit 1; }
  [[ $(ps -ww -o command= -p "$ppid") =~ (^|/)opencode-pty( |$) ]] && break
  pid=$ppid
done
{
  echo "# opencode $(opencode --version 2>/dev/null | head -n 1), captured $(date -u +%F)"
  ps -ww -o command= -p "$pid"
  ps -ww -o command= -p "$ppid"
} | sed "s#$HOME/#/Users/someone/#g" > "$OUT"
cat "$OUT"
echo "DNBG_CALL_COMMAND=${DNBG_CALL_COMMAND-unset}"
