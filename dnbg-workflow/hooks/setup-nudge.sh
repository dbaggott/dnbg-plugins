#!/usr/bin/env bash
# SessionStart hook, at startup: while the setup check reads
# `setup=incomplete`, tell the user to update the client when it is below the
# floor, and otherwise point them at the `setup` skill. A fresh
# install is otherwise told nothing.
#
# Incomplete can be where the user means to stay, with no accounts or no
# reviewer App, so the `setup_notice` option turns the notice off.
#
# It prints a `systemMessage`, which Claude Code shows to the user and keeps
# out of the model's context, where this hook's plain stdout would go the other
# way (both observed on v2.1.311). So it costs a session no tokens, and a
# session with no user is told nothing.
set -u
# shellcheck source=./lib.sh
. "$(dirname "$0")/lib.sh"

LINES=()

if option_on setup_notice; then
  RESULT=$("$(dirname "$0")/../scripts/setup-check.sh" 2>/dev/null) || RESULT=""
  case "$RESULT" in
    *$'\n'"result=OK setup=incomplete "*)
      # The rest of setup is told once the client is new enough to run it.
      BELOW=$'(^|\n)check=client state=below harness=[^ ]+ version=([0-9.]+) floor=([0-9.]+)'
      if [[ "$RESULT" =~ $BELOW ]]; then
        LINES+=("NOTICE: $(harness_phrase client-too-old "${BASH_REMATCH[3]}" "${BASH_REMATCH[2]}")")
      else
        LINES+=("NOTICE: Run $(harness_phrase skill dnbg-workflow:setup) to finish configuration.")
      fi
      ;;
  esac
fi

[ "${#LINES[@]}" -gt 0 ] || exit 0

printf '{"systemMessage":"%s"}\n' "$(system_message_text "$(printf '%s\n' "${LINES[@]}")")"
exit 0
