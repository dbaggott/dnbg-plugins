#!/usr/bin/env bash
# A dnbg plugin's options: where they live, and which source wins. Every dnbg
# plugin with options ships this file byte for byte (tests/coupling.bats), and
# declares its own name, keys and defaults beside it in `plugin-options.sh`, so
# each plugin resolves its own keys and none reads another's.
#
#   options.sh <key>     the value in force for one of this plugin's keys
#   options.sh --json    every one of this plugin's keys, as one JSON object
#
# `<key>` exits 2 for a key the plugin does not declare. Both print a line on
# stderr for each value they refuse, and for an options file they cannot read,
# so whoever ran them can tell the user the value in force is not theirs.
#
# A value comes from the first of:
#   1. `DNBG_<PLUGIN>_<KEY>`, when that variable is set, even empty. `<PLUGIN>`
#      is the plugin's name without its `dnbg-` prefix, and `<KEY>` the key's,
#      both upper-cased with `-` written `_`: `DNBG_WORKFLOW_DATA_DIR`,
#      `DNBG_AGENT_SUMMARIES_SUMMARY_DIR`, `DNBG_WORK_SUMMARY_OWNERS`;
#   2. the plugin's section of the options file,
#      `${XDG_CONFIG_HOME:-~/.config}/dnbg-plugins/config.json`, an object
#      keyed by plugin name: `{"dnbg-workflow": {"owners": "acme"}}`;
#   3. the plugin's default.
# An empty value, or one its key's rule rejects, is the default. No file inside
# a repository is read: `owners` decides whether enforcement applies, and a
# committed file could switch it off for everyone who clones the repo. Without
# `jq` the file cannot be read, so only the variables and the defaults apply.
#
# Sourced, it defines the functions below, loads the plugin's declarations and
# reads the file, and runs nothing else.
#
# What `plugin-options.sh` defines:
#   OPTIONS_PLUGIN         the plugin's name
#   OPTIONS_KEYS           its keys, space-separated
#   option_type <key>      string, bool, bool-on, size, dir, path or logins
#   option_default <key>   the default, which may call `option` for another key
#   option_rejection <key> <value>   optional: why a value cannot be used, as a
#                          fragment completing "…is unusable: %s.", or nothing

# --- what every plugin's options share ----------------------------------------

options_file() {
  printf '%s/dnbg-plugins/config.json' "${XDG_CONFIG_HOME:-$HOME/.config}"
}

# The data directory's default: `$XDG_DATA_HOME/dnbg-plugins` when that names a
# usable directory, else `~/.local/share/dnbg-plugins`. The `~` is literal: it
# is printed to an agent, which expands it when it writes.
default_data_dir() {
  local xdg="${XDG_DATA_HOME:-}"
  while [ "${xdg%/}" != "$xdg" ]; do xdg="${xdg%/}"; done
  if [ -n "$xdg" ] && [ -z "$(outside_repo_dir_rejection "$xdg")" ]; then
    printf '%s/dnbg-plugins' "$xdg"
  else
    # shellcheck disable=SC2088
    printf '~/.local/share/dnbg-plugins'
  fi
}

# The character rule every configured path shares: each is rendered into text
# an agent retypes as a shell command. POSIX classes, since range endpoints are
# collation-dependent.
path_charset_rejection() {  # <path>
  case "${1:-}" in
    *[![:alnum:]._/-]*)
      printf "it contains a character outside letters, digits and \`.\` \`_\` \`-\` \`/\`" ;;
  esac
}

# A directory outside every repo names a place of its own, absolute or under
# `~/`: a relative one would land in whichever checkout the writer stands in.
outside_repo_dir_rejection() {  # <configured-value>
  local value="${1:-}"
  while [ "${value%/}" != "$value" ]; do value="${value%/}"; done
  # The literal `~` the operator typed.
  # shellcheck disable=SC2088
  case "$value" in
    /?* | '~/'?*) ;;
    *) printf "it is neither an absolute path nor one under \`~/\`"; return ;;
  esac
  case "/$value/" in
    */../*) printf "it contains a \`..\` segment"; return ;;
  esac
  path_charset_rejection "${value#\~}"
}

# <string> with its letters moved from one case to the other, in bash alone:
# `tr` is not among the binaries the session-start path may assume, and bash 3.2
# has no case conversion of its own.
change_case() {  # <from-letters> <to-letters> <string>
  local s="$3" out='' c before i
  for ((i = 0; i < ${#s}; i++)); do
    c=${s:i:1}
    case "$1" in
      *"$c"*) before=${1%%"$c"*}; c=${2:${#before}:1} ;;
    esac
    out+=$c
  done
  printf '%s' "$out"
}
LOWER_LETTERS=abcdefghijklmnopqrstuvwxyz
UPPER_LETTERS=ABCDEFGHIJKLMNOPQRSTUVWXYZ

# --- reading ------------------------------------------------------------------

# Read the plugin's section into `_dnbg_file_<key>` once per process, so a
# lookup costs no further `jq`. Whatever writes the file afterwards, as an
# import does, calls it again. A file that is there but is not a JSON object,
# or whose section is not one, sets OPTIONS_FILE_UNREADABLE and counts as
# empty, for the caller to report. `@tsv` escapes a backslash, tab, CR or LF in
# a value, and `%b` undoes it.
load_options_file() {
  local key value file rows
  for key in $OPTIONS_KEYS; do unset "_dnbg_file_$key"; done
  # Read by the callers that report it.
  # shellcheck disable=SC2034
  OPTIONS_FILE_UNREADABLE=""
  command -v jq >/dev/null 2>&1 || return 0
  file=$(options_file)
  [ -f "$file" ] || return 0
  # shellcheck disable=SC2034
  rows=$(jq -r --arg plugin "$OPTIONS_PLUGIN" --arg keys "$OPTIONS_KEYS" '
      if type != "object" then error("not an object") else .[$plugin] // {} end
      | if type != "object" then error("not an object") else . end
      | ($keys | split(" ")) as $known
      | to_entries[] | select(.key | IN($known[]))
      | select(.value | type | IN("string", "number", "boolean"))
      | [.key, (.value | tostring)] | @tsv' "$file" 2>/dev/null) \
    || { OPTIONS_FILE_UNREADABLE=1; return 0; }
  while IFS=$'\t' read -r key value; do
    if [ -n "$key" ]; then printf -v "_dnbg_file_$key" '%b' "$value"; fi
  done <<<"$rows"
}

option_env_name() {  # <key>
  change_case "$LOWER_LETTERS-" "${UPPER_LETTERS}_" "DNBG_${OPTIONS_PLUGIN#dnbg-}_$1"
}

# The value configured for <key>, before any rule or default: the variable's
# when it is set, else the file's. Empty when neither has one.
configured_option() {  # <key>
  local env file
  env=$(option_env_name "$1")
  if [ -n "${!env+set}" ]; then
    printf '%s' "${!env}"
  else
    file="_dnbg_file_$1"
    printf '%s' "${!file:-}"
  fi
}

# The value configured for <key> in its type's form, before any rule or
# default, so what a session start reports as rejected is what `option` judges.
# Surrounding whitespace goes from a string, path or list, and a path's
# trailing slashes, so `/` is no path at all. A `logins` list is lower-cased with the spaces around its commas
# gone. A boolean reads `true` only in any casing, so a value nobody can make
# sense of fails toward doing nothing; `bool-on` the other way round. A size is
# a positive whole number of tokens, leading zeros dropped; more than nine
# digits is past any context window and refused rather than risk shell
# arithmetic overflow.
normalized_option() {  # <key>
  local value
  value=$(configured_option "$1")
  case "$(option_type "$1")" in
    string | dir | path | logins)
      value="${value#"${value%%[![:space:]]*}"}"; value="${value%"${value##*[![:space:]]}"}" ;;
  esac
  case "$(option_type "$1")" in
    dir | path) while [ "${value%/}" != "$value" ]; do value="${value%/}"; done ;;
    logins)
      while [[ "$value" == *[[:space:]],* || "$value" == *,[[:space:]]* ]]; do
        value=${value//[[:space:]],/,}; value=${value//,[[:space:]]/,}
      done
      value=$(change_case "$UPPER_LETTERS" "$LOWER_LETTERS" "$value") ;;
    bool) case "$value" in [Tt][Rr][Uu][Ee]) value=true ;; *) value=false ;; esac ;;
    bool-on) case "$value" in [Ff][Aa][Ll][Ss][Ee]) value=false ;; *) value=true ;; esac ;;
    size)
      case "$value" in ''|*[!0-9]*) value="" ;; esac
      while [ "${value#0}" != "$value" ]; do value=${value#0}; done
      [ "${#value}" -le 9 ] || value="" ;;
  esac
  printf '%s' "$value"
}

# Why <value> cannot be used for <key>: its type's rule, then the plugin's. A
# login holds letters, digits, `-`, `_` and `.`; anything else in the list,
# such as a space between two names, is refused rather than mended into a name
# nobody meant, since the list goes into shell commands.
option_value_rejection() {  # <key> <value>
  local why=""
  case "$(option_type "$1")" in
    dir) why=$(outside_repo_dir_rejection "$2") ;;
    logins)
      case "$2" in
        *[![:alnum:],_.-]*) why="it holds a character a GitHub login cannot, outside letters, digits and \`-\` \`_\` \`.\` with commas between" ;;
      esac ;;
  esac
  if [ -z "$why" ] && declare -F option_rejection >/dev/null; then
    why=$(option_rejection "$1" "$2")
  fi
  printf '%s' "$why"
}

# Why the value configured for <key> is refused, or nothing when it is unset or
# usable.
configured_rejection() {  # <key>
  local value
  value=$(normalized_option "$1")
  [ -z "$value" ] || option_value_rejection "$1" "$value"
}

# The value in force for <key>. A rejected value falls back rather than failing:
# a gate that blocked every edit over a bad value would punish the wrong thing.
# The command line reports the refusal (refusal_notes), and so does
# dnbg-workflow's session start for its own keys.
option() {  # <key>
  local value
  value=$(normalized_option "$1")
  if [ -n "$value" ] && [ -z "$(option_value_rejection "$1" "$value")" ]; then
    printf '%s' "$value"
  else
    option_default "$1"
  fi
}

option_on() {  # <key>
  [ "$(option "$1")" = true ]
}

# --- the command line ---------------------------------------------------------

# <value> as a JSON string.
json_string() {  # <value>
  local s="$1"
  s=${s//\\/\\\\}; s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}; s=${s//$'\r'/\\r}; s=${s//$'\t'/\\t}
  s=${s//[[:cntrl:]]/}
  printf '"%s"' "$s"
}

options_json() {
  local key value sep='' out='{'
  for key in $OPTIONS_KEYS; do
    value=$(option "$key")
    case "$(option_type "$key")" in
      bool | bool-on | size) ;;
      *) value=$(json_string "$value") ;;
    esac
    out="$out$sep\"$key\":$value"; sep=','
  done
  printf '%s}\n' "$out"
}

# A line on stderr for the options file when it cannot be read, and for each of
# <keys> whose configured value is refused.
refusal_notes() {  # <key>...
  local key why
  if [ -n "$OPTIONS_FILE_UNREADABLE" ]; then
    printf 'options.sh: %s is not a JSON object with an object for each plugin, so none of %s options in it is read; using the defaults\n' \
      "$(options_file)" "$OPTIONS_PLUGIN's" >&2
  fi
  for key in "$@"; do
    why=$(configured_rejection "$key")
    [ -z "$why" ] ||
      printf "options.sh: %s %s '%s' is unusable: %s; using the default\n" \
        "$OPTIONS_PLUGIN" "$key" "$(normalized_option "$key")" "$why" >&2
  done
}

# shellcheck source=./plugin-options.sh
. "$(dirname "${BASH_SOURCE[0]}")/plugin-options.sh"
load_options_file

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    --json)
      [ $# -eq 1 ] || exit 2
      # shellcheck disable=SC2086  # the keys are space-separated words
      refusal_notes $OPTIONS_KEYS; options_json ;;
    *)
      case "$#: $OPTIONS_KEYS " in
        "1:"*" $1 "*) refusal_notes "$1"; option "$1"; echo ;;
        *) echo "usage: options.sh <key> | --json, where <key> is one of: $OPTIONS_KEYS" >&2; exit 2 ;;
      esac ;;
  esac
fi
