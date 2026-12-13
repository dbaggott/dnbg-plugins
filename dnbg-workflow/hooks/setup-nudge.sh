#!/usr/bin/env bash
# SessionStart hook, at startup: tell the user what changed about their dnbg
# install, and what it still needs.
#
#   - The options file: written from Claude Code's plugin settings when it is
#     missing (`options.sh --import`), with a line naming it.
#   - The data directory: `~/.claude/dnbg`, the default before
#     `~/.local/share/dnbg`, moved to the default in force, with a link left at
#     the old path for a session still running an older release.
#   - An options file that cannot be read, which leaves every option at its
#     default.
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
# shellcheck source=../scripts/options.sh
. "$(dirname "$0")/../scripts/options.sh"

LINES=()

[ -z "$OPTIONS_FILE_UNREADABLE" ] ||
  LINES+=("WARNING: dnbg's settings file $(options_file) is not a JSON object, so every setting in it is ignored, and no repo it names is covered. Fix it, or remove it and run /dnbg-workflow:setup.")

IMPORTED=$("$(dirname "$0")/../scripts/options.sh" --import 2>/dev/null) || IMPORTED=""
if [ -n "$IMPORTED" ]; then
  LINES+=("NOTICE: dnbg's settings now live in ${IMPORTED#imported=}, copied from your Claude Code plugin settings. Change them there or with /dnbg-workflow:setup.")
  load_options_file
fi

# Only the default moves: a `data_dir` the user set, even one the loader
# rejects, names a place they chose. An existing link at the old path is a
# move already made, by this hook or by another session starting beside it. An
# empty directory at the new path holds nothing to keep, so it does not stop
# the move.
migrate_data_dir() {
  local old="$HOME/.claude/dnbg" new
  [ -z "$(configured_option data_dir)" ] || return 0
  [ -d "$old" ] && [ ! -L "$old" ] || return 0
  new=$(default_data_dir)
  # The default's literal `~`, which is for an agent to expand.
  # shellcheck disable=SC2088
  case "$new" in '~/'*) new="$HOME/${new#\~/}" ;; esac
  [ -d "$new" ] && [ ! -L "$new" ] && rmdir "$new" 2>/dev/null
  if [ -e "$new" ] || [ -L "$new" ]; then
    [ -L "$old" ] && return 0
    LINES+=("WARNING: dnbg found its files in both $old and $new, so it moved neither. It uses $new: move what you want to keep out of $old, then delete $old.")
  elif ! { mkdir -p "$(dirname "$new")" && mv "$old" "$new"; }; then
    LINES+=("WARNING: dnbg could not move its files from $old to $new. Move them yourself, then leave $old as a link to $new.")
  elif ! ln -s "$new" "$old"; then
    LINES+=("WARNING: dnbg moved its files from $old to $new, but could not leave a link at $old. Make one, so a session on an older release writes into $new.")
  else
    LINES+=("NOTICE: dnbg moved its files from $old to $new, and left $old as a link to it.")
  fi
}
migrate_data_dir

if setup_notice_enabled; then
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
