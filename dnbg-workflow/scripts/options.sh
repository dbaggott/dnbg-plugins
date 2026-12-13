#!/usr/bin/env bash
# dnbg's options: where they live, which source wins, and every default. Nothing
# else decides any of the three; every hook, script and plugin asks this file.
#
#   options.sh <key>                  the value in force
#   options.sh --json                 every option's value in force, one JSON object
#   options.sh --set <key> <value>    write <key> to the options file
#   options.sh --import               write the options file from Claude Code's
#                                     settings, when it is missing
#
# `<key>` exits 2 for a key this file does not know. `--set` and `--import`
# need `jq`; `--set` exits 1 with a reason on stderr when it cannot write, and
# warns on stderr when `DNBG_<KEY>` hides what it wrote.
# `--import` prints `imported=<file>` when it wrote the file and nothing
# otherwise, and exits 0 either way.
#
# Sourced, it defines the functions below and runs nothing: `hooks/lib.sh`
# sources it. `dnbg-comforts` ships a byte-identical copy (tests/coupling.bats),
# since it is installed without `dnbg-workflow` as often as with it.
#
# A value comes from the first of:
#   1. `DNBG_<KEY>`, the key upper-cased, when that variable is set, even empty;
#   2. the options file, `${XDG_CONFIG_HOME:-~/.config}/dnbg/config.json`, one
#      flat object of every plugin's keys; while it does not exist, the values
#      `--import` would write to it;
#   3. the default below.
# An empty value, or one its key's rule rejects, is the default. No file inside
# a repository is ever read: `owners` decides whether enforcement applies, and a
# committed file could switch it off for everyone who clones the repo.
#
# Without `jq` neither file can be read, so only `DNBG_<KEY>` and the defaults
# apply.

DNBG_OPTION_KEYS="owners worktree_path claim_label data_dir retrospective_dir findings_dir summary_dir retrospectives version_stamp auto_run_spec_reviews auto_start_pr_reviewer setup_notice main_session_handoff_size dispatched_handoff_size standard_model"

# --- defaults -----------------------------------------------------------------

DEFAULT_WORKTREE_PATH='.worktrees'
DEFAULT_CLAIM_LABEL='assigned:agent-session'
DEFAULT_MAIN_SESSION_HANDOFF_SIZE=200000
DEFAULT_DISPATCHED_HANDOFF_SIZE=150000
DEFAULT_STANDARD_MODEL='opus'

# The namespace every claim label has to sit in. `issue-workflow`'s in-progress
# check matches this prefix rather than an enumerated list, so that any
# claimant is seen without this plugin knowing about it. A label outside it
# makes this plugin's claims invisible to every other claimant and theirs
# invisible here: two workers on one issue.
CLAIM_LABEL_NAMESPACE='assigned:'

# --- what a configured value may be -------------------------------------------
#
# Each prints why a value cannot be used, as a fragment completing "…is
# unusable: %s.", and nothing when it can.

# A worktree root is repo-relative: an absolute or `~` path puts worktrees where
# `.gitignore` cannot cover them and `git-workflow`'s cleanup does not look, and
# a `..` segment escapes the same way while looking relative. The value is also
# rendered into text an agent retypes as a shell command, hence the leading `-`
# and the character rule.
worktree_path_rejection() {  # <configured-value>
  # A `case` pattern matching the literal `~` the operator typed.
  # shellcheck disable=SC2088
  case "${1:-}" in
    /*) printf 'it is an absolute path' ;;
    '~' | '~/'*) printf 'it is a home-relative path' ;;
    '..' | '../'* | *'/..' | *'/../'*) printf "it contains a \`..\` segment that escapes the repo" ;;
    -*) printf 'it starts with a dash, which git reads as an option rather than a path' ;;
    *) path_charset_rejection "$1" ;;
  esac
}

# The character rule every configured path shares: each is rendered into text
# an agent retypes as a shell command.
path_charset_rejection() {  # <path>
  case "${1:-}" in
    # POSIX classes, since range endpoints are collation-dependent.
    *[![:alnum:]._/-]*)
      printf "it contains a character outside letters, digits and \`.\` \`_\` \`-\` \`/\`" ;;
  esac
}

# The bare namespace is matched first: `assigned:` passes the prefix test while
# naming no claimant.
claim_label_rejection() {  # <configured-value>
  case "${1:-}" in
    "$CLAIM_LABEL_NAMESPACE")
      printf "it is the bare \`%s\` namespace with nothing after the colon" "$CLAIM_LABEL_NAMESPACE" ;;
    "$CLAIM_LABEL_NAMESPACE"*) ;;
    *) printf "it is outside the \`%s\` namespace" "$CLAIM_LABEL_NAMESPACE" ;;
  esac
}

# A directory outside every repo names a place of its own, absolute or under
# `~/`: a relative one would land in whichever checkout the writer stands in.
# Judged after the trailing slashes go, as resolve_outside_repo_dir uses it.
outside_repo_dir_rejection() {  # <configured-value>
  local value="${1:-}"
  while [ "${value%/}" != "$value" ]; do value="${value%/}"; done
  # The literal `~` the operator typed, as in worktree_path_rejection.
  # shellcheck disable=SC2088
  case "$value" in
    /?* | '~/'?*) ;;
    *) printf "it is neither an absolute path nor one under \`~/\`"; return ;;
  esac
  path_charset_rejection "${value#\~}"
}

# The data directory's default: `$XDG_DATA_HOME/dnbg` when that variable names
# a usable directory, else `~/.local/share/dnbg`. The `~` is literal: it is
# printed to an agent, which expands it when it writes.
default_data_dir() {
  local xdg="${XDG_DATA_HOME:-}"
  while [ "${xdg%/}" != "$xdg" ]; do xdg="${xdg%/}"; done
  if [ -n "$xdg" ] && [ -z "$(outside_repo_dir_rejection "$xdg")" ]; then
    printf '%s/dnbg' "$xdg"
  else
    # shellcheck disable=SC2088
    printf '~/.local/share/dnbg'
  fi
}

# --- the options file ---------------------------------------------------------

options_file() {
  printf '%s/dnbg/config.json' "${XDG_CONFIG_HOME:-$HOME/.config}"
}

# Claude Code's user settings, where its `/plugin configure` kept the options of
# dnbg releases before this file.
claude_settings_file() {
  printf '%s/settings.json' "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
}

# The options `--import` takes from Claude Code's settings, as one flat JSON
# object, or nothing when there are none. A one-time migration, not a merge: a
# key `dnbg-workflow` declares comes from its entry alone, and a key only one
# other plugin declares from that plugin's. An empty value was a cleared field
# there, and `~/.claude/dnbg` was the default `data_dir` a dialog may have saved
# unasked, so neither is taken: either would keep the data directory from
# moving. Matched on the plugin name, whatever marketplace it came from.
claude_options_json() {
  command -v jq >/dev/null 2>&1 || return 0
  jq -c '
    def from($plugin; $keys):
      [.pluginConfigs // {} | to_entries[]
       | select(.key | startswith($plugin + "@")) | .value.options // {} | to_entries[]
       | select(.key | IN($keys[]))
       | select(.value | type | IN("string", "number", "boolean"))
       | select(.value != "")
       | select(.key != "data_dir" or (.value | tostring | rtrimstr("/")) != "~/.claude/dnbg")]
      | from_entries;
    (from("dnbg-workflow"; ["owners", "worktree_path", "claim_label", "data_dir",
       "retrospective_dir", "findings_dir", "retrospectives", "version_stamp",
       "auto_run_spec_reviews", "auto_start_pr_reviewer", "setup_notice",
       "main_session_handoff_size", "dispatched_handoff_size"])
     + from("dnbg-agent-summaries"; ["summary_dir"])
     + from("dnbg-comforts"; ["standard_model"]))
    | select(length > 0)' "$(claude_settings_file)" 2>/dev/null || true
}

# Read the file's values into `_dnbg_file_<key>` once per process, so each
# lookup costs no further `jq`. Runs when this file is sourced; whatever writes
# the file afterwards, as an import does, calls it again.
#
# A file that is there but is not a JSON object sets OPTIONS_FILE_UNREADABLE
# and counts as empty: every option at its default, `owners` included, so
# `rules-payload.sh` and `setup-nudge.sh` say so rather than let the gates go
# quiet unannounced. `@tsv` escapes a backslash, tab, CR or LF in a value, and
# `%b` undoes it.
load_options_file() {
  local key value file rows
  for key in $DNBG_OPTION_KEYS; do unset "_dnbg_file_$key"; done
  # Read by the hooks that report it.
  # shellcheck disable=SC2034
  OPTIONS_FILE_UNREADABLE=""
  command -v jq >/dev/null 2>&1 || return 0
  file=$(options_file)
  if [ -f "$file" ]; then
    # shellcheck disable=SC2034
    rows=$(options_rows < "$file") || { OPTIONS_FILE_UNREADABLE=1; return 0; }
  else
    rows=$(claude_options_json | options_rows) || rows=""
  fi
  while IFS=$'\t' read -r key value; do
    if [ -n "$key" ]; then printf -v "_dnbg_file_$key" '%b' "$value"; fi
  done <<<"$rows"
}

# A key and value a line, for every known key of the object on stdin with a
# scalar value; fails on anything but an object.
options_rows() {
  jq -r --arg keys "$DNBG_OPTION_KEYS" '
    if type != "object" then error("not an object") else . end
    | ($keys | split(" ")) as $known
    | to_entries[] | select(.key | IN($known[]))
    | select(.value | type | IN("string", "number", "boolean"))
    | [.key, (.value | tostring)] | @tsv' 2>/dev/null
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

# The value configured for <key>, before any default: `DNBG_<KEY>` when set,
# else the file's. Empty when neither has one.
configured_option() {  # <key>
  local env file
  env="DNBG_$(change_case "$LOWER_LETTERS" "$UPPER_LETTERS" "$1")"
  if [ -n "${!env+set}" ]; then
    printf '%s' "${!env}"
  else
    file="_dnbg_file_$1"
    printf '%s' "${!file:-}"
  fi
}

# --- values in force ----------------------------------------------------------
#
# A rejected value falls back rather than failing: `rules-payload.sh` is where
# the operator is told why, once per session, and a gate that blocked every edit
# over a bad value would punish the wrong thing. Trailing slashes go before the
# emptiness test, so `.worktrees/` is `.worktrees` and `/` is no root at all.

resolve_worktree_path() {
  local value
  value=$(configured_option worktree_path)
  while [ "${value%/}" != "$value" ]; do value="${value%/}"; done
  if [ -n "$value" ] && [ -z "$(worktree_path_rejection "$value")" ]; then
    printf '%s' "$value"
  else
    printf '%s' "$DEFAULT_WORKTREE_PATH"
  fi
}

resolve_claim_label() {
  local value
  value=$(configured_option claim_label)
  if [ -n "$value" ] && [ -z "$(claim_label_rejection "$value")" ]; then
    printf '%s' "$value"
  else
    printf '%s' "$DEFAULT_CLAIM_LABEL"
  fi
}

resolve_outside_repo_dir() {  # <configured-value> <default>
  local value="${1:-}"
  while [ "${value%/}" != "$value" ]; do value="${value%/}"; done
  if [ -n "$value" ] && [ -z "$(outside_repo_dir_rejection "$value")" ]; then
    printf '%s' "$value"
  else
    printf '%s' "$2"
  fi
}

resolve_data_dir() {
  resolve_outside_repo_dir "$(configured_option data_dir)" "$(default_data_dir)"
}

resolve_retrospective_dir() {
  resolve_outside_repo_dir "$(configured_option retrospective_dir)" "$(resolve_data_dir)/retrospectives"
}

resolve_findings_dir() {
  resolve_outside_repo_dir "$(configured_option findings_dir)" "$(resolve_data_dir)/findings"
}

resolve_summary_dir() {
  resolve_outside_repo_dir "$(configured_option summary_dir)" "$(resolve_data_dir)/agent-summaries"
}

# The owners as the gates match them: lower-case, keeping only the characters
# a GitHub login holds, and the commas between them. The list is rendered into
# the rules and into shell commands, and nothing else in it names anyone.
resolve_owners() {
  local value
  value=$(configured_option owners)
  change_case "$UPPER_LETTERS" "$LOWER_LETTERS" "${value//[^[:alnum:],_.-]/}"
}

resolve_standard_model() {
  local value
  value=$(configured_option standard_model)
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "${value:-$DEFAULT_STANDARD_MODEL}"
}

# Whether a boolean option is on. Off unless the value reads `true` in any
# casing, so a value nobody can make sense of fails toward doing nothing: each
# of these publishes, writes files or spawns agents. `case` rather than `tr`,
# since this runs on the session-start path, where a missing `tr` would take
# the rules down with it.
option_on() {  # <value>
  case "$1" in
    [Tt][Rr][Uu][Ee]) return 0 ;;
  esac
  return 1
}

version_stamp_enabled() { option_on "$(configured_option version_stamp)"; }
retrospectives_enabled() { option_on "$(configured_option retrospectives)"; }
auto_run_spec_reviews_enabled() { option_on "$(configured_option auto_run_spec_reviews)"; }
auto_start_pr_reviewer_enabled() { option_on "$(configured_option auto_start_pr_reviewer)"; }

# The one boolean that defaults to on: only `false`, in any casing, turns the
# setup notice off.
setup_notice_enabled() {
  case "$(configured_option setup_notice)" in
    [Ff][Aa][Ll][Ss][Ee]) return 1 ;;
  esac
  return 0
}

# A handoff size, or the default when the value is not a positive whole number
# of tokens. Leading zeros go, so the value printed is the one compared against;
# more than nine digits is past any context window, and refused rather than
# risk shell arithmetic overflow.
resolve_handoff_size() {  # <value> <default>
  local v="$1"
  case "$v" in
    ''|*[!0-9]*) printf '%s' "$2"; return ;;
  esac
  while [ "${v#0}" != "$v" ]; do v=${v#0}; done
  if [ -z "$v" ] || [ "${#v}" -gt 9 ]; then printf '%s' "$2"; else printf '%s' "$v"; fi
}

main_session_handoff_size() {
  resolve_handoff_size "$(configured_option main_session_handoff_size)" "$DEFAULT_MAIN_SESSION_HANDOFF_SIZE"
}

dispatched_handoff_size() {
  resolve_handoff_size "$(configured_option dispatched_handoff_size)" "$DEFAULT_DISPATCHED_HANDOFF_SIZE"
}

# The value in force for any key, as the CLI prints it. Booleans print `true` or
# `false`.
option_value() {  # <key>
  case "$1" in
    owners) resolve_owners ;;
    worktree_path) resolve_worktree_path ;;
    claim_label) resolve_claim_label ;;
    data_dir) resolve_data_dir ;;
    retrospective_dir) resolve_retrospective_dir ;;
    findings_dir) resolve_findings_dir ;;
    summary_dir) resolve_summary_dir ;;
    retrospectives | version_stamp | auto_run_spec_reviews | auto_start_pr_reviewer)
      if "${1}_enabled"; then printf true; else printf false; fi ;;
    setup_notice) if setup_notice_enabled; then printf true; else printf false; fi ;;
    main_session_handoff_size) main_session_handoff_size ;;
    dispatched_handoff_size) dispatched_handoff_size ;;
    standard_model) resolve_standard_model ;;
    *) return 2 ;;
  esac
}

# --- the command line ---------------------------------------------------------

# <value> as a JSON string. The paths and labels are held to the character rule
# above; `owners` and `standard_model` are not, so quotes, backslashes and
# control characters are escaped here.
json_string() {  # <value>
  local s="$1"
  s=${s//\\/\\\\}; s=${s//\"/\\\"}
  s=${s//$'\n'/\\n}; s=${s//$'\r'/\\r}; s=${s//$'\t'/\\t}
  s=${s//[[:cntrl:]]/}
  printf '"%s"' "$s"
}

options_json() {
  local key value sep='' out='{'
  for key in $DNBG_OPTION_KEYS; do
    value=$(option_value "$key")
    case "$key" in
      retrospectives | version_stamp | auto_run_spec_reviews | auto_start_pr_reviewer | setup_notice \
        | main_session_handoff_size | dispatched_handoff_size) ;;
      *) value=$(json_string "$value") ;;
    esac
    out="$out$sep\"$key\":$value"; sep=','
  done
  printf '%s}\n' "$out"
}

# Write <json> to <file> through a temporary file in the same directory, so a
# reader never sees half of it. With `--new`, only when <file> does not exist:
# the link fails when it does, so two importers racing write it once.
write_json_file() {  # <file> <json> [--new]
  local file="$1" tmp
  mkdir -p "$(dirname "$file")" || return 1
  tmp=$(mktemp "$file.XXXXXX") || return 1
  printf '%s\n' "$2" > "$tmp" || { rm -f "$tmp"; return 1; }
  if [ "${3:-}" = --new ]; then
    ln "$tmp" "$file" 2>/dev/null; local status=$?
    rm -f "$tmp"; return $status
  fi
  mv -f "$tmp" "$file"
}

# Booleans and sizes are written as JSON booleans and numbers when the value is
# one, so the file reads as a person would write it; anything else as a string.
set_option() {  # <key> <value>
  local key="$1" file current json
  case " $DNBG_OPTION_KEYS " in *" $key "*) ;; *) echo "options.sh: unknown key '$key'" >&2; return 2 ;; esac
  command -v jq >/dev/null 2>&1 || { echo "options.sh: --set needs jq" >&2; return 1; }
  file=$(options_file)
  current='{}'
  if [ -f "$file" ]; then
    current=$(jq -c 'if type == "object" then . else error("not an object") end' "$file" 2>/dev/null) \
      || { echo "options.sh: $file is not a JSON object; fix or remove it" >&2; return 1; }
  else
    # The first write starts from what the import would have written, so
    # setting one key does not drop the rest.
    current=$(claude_options_json); current=${current:-'{}'}
  fi
  json=$(jq -c --arg k "$key" --arg v "$2" '
    .[$k] = (if ($k | IN("retrospectives", "version_stamp", "auto_run_spec_reviews",
                         "auto_start_pr_reviewer", "setup_notice"))
                and ($v | ascii_downcase | IN("true", "false"))
             then ($v | ascii_downcase == "true")
             elif ($k | endswith("_handoff_size")) and ($v | test("^[0-9]+$"))
             then ($v | tonumber)
             else $v end)' <<<"$current") || return 1
  write_json_file "$file" "$json" || { echo "options.sh: could not write $file" >&2; return 1; }
  local env
  env="DNBG_$(change_case "$LOWER_LETTERS" "$UPPER_LETTERS" "$key")"
  [ -z "${!env+set}" ] ||
    echo "options.sh: wrote $key to $file, but $env is set in the environment and wins over it" >&2
  return 0
}

import_options() {
  local file json
  file=$(options_file)
  [ -e "$file" ] && return 0
  json=$(claude_options_json)
  [ -n "$json" ] || return 0
  write_json_file "$file" "$json" --new && printf 'imported=%s\n' "$file"
  return 0
}

load_options_file

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    --json) [ $# -eq 1 ] || exit 2; options_json ;;
    --set) [ $# -eq 3 ] || exit 2; set_option "$2" "$3" ;;
    --import) [ $# -eq 1 ] || exit 2; import_options ;;
    -* | '') echo "usage: options.sh <key> | --json | --set <key> <value> | --import" >&2; exit 2 ;;
    *) [ $# -eq 1 ] || exit 2; option_value "$1" || { echo "options.sh: unknown key '$1'" >&2; exit 2; }; echo ;;
  esac
fi
