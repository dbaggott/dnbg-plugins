#!/usr/bin/env bash
# Whether a dispatched author that just marked its PR ready hands it to a
# shepherd or carries on to its own watch, from the size of its context.
#
#   ready-handoff.sh --agent=<id> [--size=<tokens>]
#
# <id> is the agent id the Agent tool returned on dispatch, without the
# transcript's `agent-` prefix. `--size` is the dispatched handoff size. It
# defaults to the `dispatched_handoff_size` default in scripts/plugin-options.sh; pass the value a
# session-start note names, since plugin options reach no script an agent runs.
#
# Prints exactly one line, then exits 0:
#   result=OK next=SHEPHERD tokens=<n> size=<n>        at the size or above
#   result=OK next=CARRY_ON tokens=<n> size=<n>        below it
#   result=OK next=SHEPHERD tokens=unknown reason=<context-size.sh reason> size=<n>
#   result=ERROR reason=bad-args|context-size
# `bad-args` includes an id `context-size.sh` refuses; stderr says what is wrong.
# `context-size` means that script answered something else.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../hooks/lib.sh
. "$HERE/../hooks/lib.sh"

bad_args() { echo "result=ERROR reason=bad-args"; echo "ready-handoff.sh: $1" >&2; exit 0; }

AGENT=""; SIZE=$(option_default dispatched_handoff_size)
for arg in "$@"; do
  case "$arg" in
    --agent=*) AGENT="${arg#*=}" ;;
    --size=*) SIZE="${arg#*=}" ;;
    *) bad_args "unknown argument: $arg" ;;
  esac
done
[ -n "$AGENT" ] || bad_args "--agent needs an id"
[[ "$SIZE" =~ ^[1-9][0-9]{0,8}$ ]] || bad_args "--size is a whole number of tokens: $SIZE"

# It exits 2 on a bad id, which its result line already says.
READ=$("$HERE/context-size.sh" --agent="$AGENT") || true
case "$READ" in
  "result=OK tokens="*)
    TOKENS="${READ#result=OK tokens=}"
    NEXT=CARRY_ON; [ "$TOKENS" -lt "$SIZE" ] || NEXT=SHEPHERD
    echo "result=OK next=$NEXT tokens=$TOKENS size=$SIZE" ;;
  "result=UNKNOWN reason="*)
    echo "result=OK next=SHEPHERD tokens=unknown reason=${READ#result=UNKNOWN reason=} size=$SIZE" ;;
  "result=ERROR reason=bad-args") echo "$READ" ;;
  *) echo "result=ERROR reason=context-size" ;;
esac
