#!/usr/bin/env bash
# What only dnbg-workflow does with dnbg's options and directories, beside the
# resolver every plugin shares (options.sh): write a key into any dnbg plugin's
# section of the options file, import the options Claude Code kept before that
# file, and move dnbg's directories from their old names to `dnbg-plugins`.
#
#   options-admin.sh set <plugin> <key> <value>
#   options-admin.sh import
#   options-admin.sh move config|data
#
# `set` writes <value> as a string into <plugin>'s section, keeping the rest;
# it exits 1 with a reason on stderr when it cannot write, 2 on a plugin it does
# not know or a malformed key, and warns on stderr when `DNBG_<PLUGIN>_<KEY>`
# hides what it wrote. `import` prints `imported=<file>` when it wrote the file
# and nothing otherwise. `move` prints one line, or nothing when there is
# nothing to move:
#   moved=<old> to=<new>          moved, and <old> left as a link to <new>
#   unlinked=<old> to=<new>       moved, but the link could not be made
#   failed=<old> to=<new>         not moved
#   both=<old> and=<new>          both are real directories, so neither moved
# Both `set` and `import` need `jq`. All three exit 0 unless stated.
#
# Sourced, it defines the functions below and runs nothing.

# shellcheck source=./options.sh
. "$(dirname "${BASH_SOURCE[0]}")/options.sh"
# shellcheck source=./lib-harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib-harness.sh"

# Every dnbg plugin with options of its own.
DNBG_PLUGINS="dnbg-workflow dnbg-agent-summaries dnbg-comforts dnbg-work-summary"

# Claude Code's user settings, where `/plugin configure` kept each dnbg plugin's
# options before the options file.
claude_settings_file() {
  printf '%s/settings.json' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
}

# Write <json> to the options file through a temporary file beside it, so a
# reader never sees half of it. With `--new`, only when the file does not
# exist: the link fails when it does, so two importers racing write it once.
write_options_file() {  # <json> [--new]
  local file tmp status
  file=$(options_file)
  mkdir -p "$(dirname "$file")" || return 1
  tmp=$(mktemp "$file.XXXXXX") || return 1
  printf '%s\n' "$1" > "$tmp" || { rm -f "$tmp"; return 1; }
  if [ "${2:-}" = --new ]; then
    ln "$tmp" "$file" 2>/dev/null; status=$?
    rm -f "$tmp"; return $status
  fi
  mv -f "$tmp" "$file"
}

set_option() {  # <plugin> <key> <value>
  local file current json env
  # A write into a config directory created before the old one moved would
  # leave both, which no later move resolves.
  move_config_dir > /dev/null
  case " $DNBG_PLUGINS " in *" $1 "*) ;; *) echo "options-admin.sh: unknown plugin '$1'" >&2; return 2 ;; esac
  case "$2" in '' | *[!a-z_]*) echo "options-admin.sh: malformed key '$2'" >&2; return 2 ;; esac
  command -v jq >/dev/null 2>&1 || { echo "options-admin.sh: set needs jq" >&2; return 1; }
  file=$(options_file)
  current='{}'
  if [ -f "$file" ]; then
    current=$(jq -c --arg p "$1" 'if type == "object" and (.[$p] // {} | type) == "object" then . else error("") end' \
      "$file" 2>/dev/null) || { echo "options-admin.sh: $file is not a JSON object of sections; fix or remove it" >&2; return 1; }
  fi
  json=$(jq -c --arg p "$1" --arg k "$2" --arg v "$3" '.[$p][$k] = $v' <<<"$current") || return 1
  write_options_file "$json" || { echo "options-admin.sh: could not write $file" >&2; return 1; }
  env=$(change_case "$LOWER_LETTERS-" "${UPPER_LETTERS}_" "DNBG_${1#dnbg-}_$2")
  [ -z "${!env+set}" ] ||
    echo "options-admin.sh: wrote $2 for $1 to $file, but $env is set in the environment and wins over it" >&2
  return 0
}

# Each dnbg plugin's `pluginConfigs` options, in that plugin's section, as one
# JSON object, or nothing when there are none. Matched on the plugin name,
# whatever marketplace it came from. An empty value was a cleared field, and a
# `data_dir` of `~/.claude/dnbg` the old default a dialog may have saved unasked,
# so neither is taken.
claude_options_json() {
  command -v jq >/dev/null 2>&1 || return 0
  jq -c --arg plugins "$DNBG_PLUGINS" '
    [ ($plugins | split(" "))[] as $p
      | [.pluginConfigs // {} | to_entries[]
         | select(.key | startswith($p + "@")) | .value.options // {} | to_entries[]
         | select(.value | type | IN("string", "number", "boolean"))
         | select(.value != "")
         | select(.key != "data_dir" or (.value | tostring | rtrimstr("/")) != "~/.claude/dnbg")]
      | select(length > 0) | {key: $p, value: from_entries} ]
    | from_entries | select(length > 0)' "$(claude_settings_file)" 2>/dev/null || true
}

import_options() {
  local json
  [ -e "$(options_file)" ] && return 0
  json=$(claude_options_json)
  [ -n "$json" ] || return 0
  write_options_file "$json" --new && printf 'imported=%s\n' "$(options_file)"
  return 0
}

# Move <old> to <new> and leave a link behind, when <old> is a real directory
# and <new> does not exist; an empty directory at <new> holds nothing to keep.
# A link at <old> is a move already made, by this or a session starting beside
# it, so it is never reported as a second directory.
move_dir() {  # <old> <new>
  local old="$1" new="$2"
  [ -d "$old" ] && [ ! -L "$old" ] || return 0
  if [ -d "$new" ] && [ ! -L "$new" ]; then rmdir "$new" 2>/dev/null; fi
  if [ -e "$new" ] || [ -L "$new" ]; then
    [ -L "$old" ] || echo "both=$old and=$new"
    return 0
  fi
  mkdir -p "$(dirname "$new")" || { echo "failed=$old to=$new"; return 0; }
  # Checked again just before the move, which narrows the window in which a
  # session starting beside this one moves it first.
  [ -d "$old" ] && [ ! -L "$old" ] && [ ! -e "$new" ] || return 0
  if ! mv "$old" "$new"; then
    echo "failed=$old to=$new"
  elif ! ln -s "$new" "$old"; then
    echo "unlinked=$old to=$new"
  else
    echo "moved=$old to=$new"
  fi
}

# The config directory moves before an import writes the options file into it.
move_config_dir() {
  local base="${XDG_CONFIG_HOME:-$HOME/.config}"
  move_dir "$base/dnbg" "$base/dnbg-plugins"
}

move_data_dir() {
  local new
  new=$(default_data_dir)
  # The default's literal `~`, which is for an agent to expand.
  # shellcheck disable=SC2088
  case "$new" in '~/'*) new="$HOME/${new#\~/}" ;; esac
  move_dir "$HOME/.claude/dnbg" "$new"
}

# What a session start changes, as the lines it tells the user, one a line:
# the config directory's move, which comes before the import writes into it,
# the import, an options file that cannot be read, and the data directory's
# move. Every option read after this sees the imported file.
session_start_notices() {
  move_notice "its settings" "$(move_config_dir)"
  load_options_file
  local imported
  imported=$(import_options 2>/dev/null) || imported=""
  if [ -n "$imported" ]; then
    echo "NOTICE: dnbg's settings now live in ${imported#imported=}, copied from your Claude Code plugin settings. Change them there or with $(harness_phrase skill dnbg-workflow:setup)."
    load_options_file
  fi
  [ -z "$OPTIONS_FILE_UNREADABLE" ] ||
    echo "WARNING: dnbg could not read its settings file $(options_file), which must be a JSON object with a section per plugin, so every dnbg-workflow setting in it is ignored, and no repo it names is covered. Fix it, or remove it and run $(harness_phrase skill dnbg-workflow:setup)."
  move_notice "its files" "$(move_data_dir)"
}

# One line for a `move` result, naming what moved.
move_notice() {  # <what> <result line>
  local r="$2" old new
  case "$r" in
    moved=*) old=${r#moved=}; new=${old#* to=}; old=${old% to=*}
      echo "NOTICE: dnbg moved $1 from $old to $new, and left $old as a link to it." ;;
    unlinked=*) old=${r#unlinked=}; new=${old#* to=}; old=${old% to=*}
      echo "WARNING: dnbg moved $1 from $old to $new, but could not leave a link at $old. Make one, so whatever still names $old reaches $new." ;;
    failed=*) old=${r#failed=}; new=${old#* to=}; old=${old% to=*}
      echo "WARNING: dnbg could not move $1 from $old to $new. Move them yourself, then leave $old as a link to $new." ;;
    both=*) old=${r#both=}; new=${old#* and=}; old=${old% and=*}
      echo "WARNING: dnbg found $1 in both $old and $new, so it moved neither. It uses $new: move what you want to keep out of $old, then delete $old." ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-} $#" in
    'set 4') set_option "$2" "$3" "$4" ;;
    'import 1') import_options ;;
    'move 2')
      case "$2" in
        config) move_config_dir ;;
        data) move_data_dir ;;
        *) exit 2 ;;
      esac ;;
    *) echo "usage: options-admin.sh set <plugin> <key> <value> | import | move config|data" >&2; exit 2 ;;
  esac
fi
