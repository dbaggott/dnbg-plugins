#!/usr/bin/env bash
# Records this plugin's scripts directory as dnbg-inbox's merge performer, for
# the `setup` skill, which runs it on every run so that the record follows the
# installed version.
#
#   record-merge-performer.sh
#
# Writes the `performer` key of `${XDG_CONFIG_HOME:-~/.config}/dnbg-inbox/config.json`,
# keeping the file's other keys, its mode and a symlink to it. A file that is
# not a JSON object is replaced, since dnbg-inbox reads nothing else from it.
# Prints one line, then exits 0:
#   result=OK record=<file> performer=<dir>
#   result=ERROR reason=bad-args|no-jq|write-failed record=<file>
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
RECORD="${XDG_CONFIG_HOME:-$HOME/.config}/dnbg-inbox/config.json"

fail() { echo "result=ERROR reason=$1 record=$RECORD"; exit 0; }

[ $# -eq 0 ] || fail bad-args
command -v jq >/dev/null 2>&1 || fail no-jq

CURRENT=$(jq -c 'objects' "$RECORD" 2>/dev/null || true)
[ -n "$CURRENT" ] || CURRENT='{}'
mkdir -p "$(dirname "$RECORD")" 2>/dev/null || fail write-failed
NEW=$(jq -n --argjson current "$CURRENT" --arg dir "$HERE" '$current + {performer: $dir}') ||
  fail write-failed
printf '%s\n' "$NEW" 2>/dev/null > "$RECORD" || fail write-failed
echo "result=OK record=$RECORD performer=$HERE"
