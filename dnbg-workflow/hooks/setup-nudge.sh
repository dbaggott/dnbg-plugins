#!/usr/bin/env bash
# SessionStart hook, at startup: tell the user what changed about their dnbg
# install, and what it still needs.
#
#   - dnbg's directories, moved from their old names to `dnbg-plugins`
#     (`options-admin.sh move`): the config directory, `~/.config/dnbg`, first,
#     then the data directory, `~/.claude/dnbg`, each with a link left at the old
#     path for whatever still names it.
#   - The options file: written from Claude Code's plugin settings when it is
#     missing (`options-admin.sh import`), with a line naming it.
#   - An options file that cannot be read, which leaves every option in it at
#     its default.
#   - While the setup check reads `setup=incomplete`: update Claude Code when the
#     client is below the floor, and otherwise run the `setup` skill. The
#     `setup_notice` option turns this one off, since incomplete can be where
#     the user means to stay.
#
# It prints a `systemMessage`, which Claude Code shows to the user and keeps
# out of the model's context, where this hook's plain stdout would go the other
# way (both observed on v2.1.311). So it costs a session no tokens, and a
# session with no user is told nothing.
set -u
# shellcheck source=../scripts/options-admin.sh
. "$(dirname "$0")/../scripts/options-admin.sh"

LINES=()

# One line for a `move` result, naming what moved.
move_line() {  # <what> <result line>
  local r="$2" old new
  case "$r" in
    moved=*) old=${r#moved=}; new=${old#* to=}; old=${old% to=*}
      LINES+=("NOTICE: dnbg moved $1 from $old to $new, and left $old as a link to it.") ;;
    unlinked=*) old=${r#unlinked=}; new=${old#* to=}; old=${old% to=*}
      LINES+=("WARNING: dnbg moved $1 from $old to $new, but could not leave a link at $old. Make one, so whatever still names $old reaches $new.") ;;
    failed=*) old=${r#failed=}; new=${old#* to=}; old=${old% to=*}
      LINES+=("WARNING: dnbg could not move $1 from $old to $new. Move them yourself, then leave $old as a link to $new.") ;;
    both=*) old=${r#both=}; new=${old#* and=}; old=${old% and=*}
      LINES+=("WARNING: dnbg found $1 in both $old and $new, so it moved neither. It uses $new: move what you want to keep out of $old, then delete $old.") ;;
  esac
}

move_line "its settings" "$(move_config_dir)"
load_options_file

[ -z "$OPTIONS_FILE_UNREADABLE" ] ||
  LINES+=("WARNING: dnbg could not read its settings file $(options_file), which must be a JSON object with a section per plugin, so every dnbg-workflow setting in it is ignored, and no repo it names is covered. Fix it, or remove it and run /dnbg-workflow:setup.")

IMPORTED=$(import_options 2>/dev/null) || IMPORTED=""
if [ -n "$IMPORTED" ]; then
  LINES+=("NOTICE: dnbg's settings now live in ${IMPORTED#imported=}, copied from your Claude Code plugin settings. Change them there or with /dnbg-workflow:setup.")
  load_options_file
fi

move_line "its files" "$(move_data_dir)"

if option_on setup_notice; then
  RESULT=$("$(dirname "$0")/../scripts/setup-check.sh" 2>/dev/null) || RESULT=""
  case "$RESULT" in
    *$'\n'"result=OK setup=incomplete "*)
      # The rest of setup is told once the client is new enough to run it. On a
      # Homebrew or other package-manager install, `claude update` names the
      # command that updates it.
      BELOW=$'(^|\n)check=claude-code state=below version=([0-9.]+) floor=([0-9.]+)'
      if [[ "$RESULT" =~ $BELOW ]]; then
        LINES+=("NOTICE: dnbg needs Claude Code ${BASH_REMATCH[3]} or newer, and this is ${BASH_REMATCH[2]}. Run \`claude update\` in a terminal.")
      else
        LINES+=('NOTICE: Run /dnbg-workflow:setup to finish configuration.')
      fi
      ;;
  esac
fi

[ "${#LINES[@]}" -gt 0 ] || exit 0

MSG=""
for line in "${LINES[@]}"; do
  line=${line//\\/\\\\}; line=${line//\"/\\\"}
  MSG="${MSG:+$MSG\\n}$line"
done

# Claude Code prints the message in grey, which is easy to read past, and passes
# ANSI colour through to the terminal (observed on v2.1.311). Only the terminal
# client is known to render it, so every other entry point gets plain text.
if [ "${CLAUDE_CODE_ENTRYPOINT:-}" = cli ] && [ -z "${NO_COLOR:-}" ]; then
  MSG="\\u001b[1;33m$MSG\\u001b[0m"
fi
printf '{"systemMessage":"%s"}\n' "$MSG"
exit 0
