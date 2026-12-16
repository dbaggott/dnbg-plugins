#!/usr/bin/env bash
# What differs between coding-agent harnesses, behind one set of functions.
# Sourced, never executed.
#
# Each harness's entries live in `harness/<name>.sh` beside this file, so a port
# adds its own file and edits nothing here. An entry file defines:
#
#   harness_install_patterns              case patterns, one per line, each
#                                         matching the start of an installed
#                                         copy of dnbg-workflow's directory, with
#                                         a trailing `/`
#   harness_session_id                    this session's id, or nothing
#   harness_root_session_id               the id of the session at the root of
#                                         this one's dispatch tree, which is this
#                                         session's own in a main session, or
#                                         nothing
#   harness_claim_id                      the short id an issue claim is made,
#                                         matched and released under, from the
#                                         root session's id, so a dispatched
#                                         agent's claims are its dispatcher's;
#                                         or nothing
#   harness_plugin_root                   the plugin's root directory
#   harness_tool <capability>             the tool name, or names joined by `|`,
#                                         for shell, file-edit, question,
#                                         fillable-question (a question tool
#                                         whose prompt the inbox can fill in),
#                                         notify
#   harness_hook_dispatched <hook-json>   0 for the main session, 1 for a
#                                         dispatched agent, from a hook's input
#   harness_agent_id <id>                 0 when <id> has the shape of the
#                                         agent id a dispatch returns here;
#                                         otherwise prints what one is, as a
#                                         fragment completing "an agent id is",
#                                         and returns 1
#   harness_context_size [agent]          context-size.sh's result line
#   harness_session_usage <nonce>         session-usage.sh's result lines
#   harness_call_shell                    the current call: sets CALL_PID and
#                                         CALL_START, which name it in a claim
#                                         (its shell's pid and start time where
#                                         a shell carries the call), and
#                                         CALL_COMMANDS, the command's possible
#                                         spellings, or returns 2 when what it
#                                         reads is not in the shape the entry
#                                         expects
#   harness_phrase_entry <key> [args]     the phrase for <key>, one line, for
#                                         every key harness_phrase_neutral
#                                         answers, or returns 1
#   harness_client_version                the running client's version as
#                                         x.y.z, or nothing
#   harness_client_floor                  the oldest client version x.y.z the
#                                         installed dnbg plugins support
#
# and may define, where its harness reports more than the hook records show:
#
#   harness_hooks_ready                   0 when nothing the harness reports
#                                         stops dnbg's hooks running for this
#                                         call; otherwise prints a reason and a
#                                         line saying what to do, and returns 1
#   harness_setup_checks                  setup-check.sh's lines for this
#                                         harness, `check=<name> state=<ok|open|
#                                         unknown> …`, one per check
#
# Everything else here is harness-neutral: which harness this is, the phrase
# lookup, dnbg's session-state directory, and the hook liveness records.

# The exit a hook check denies with, its reason on stdout (hooks/adapters/).
# shellcheck disable=SC2034  # read by the checks and adapters that source this
DNBG_DENY=10

LIB_HARNESS_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# The harness this process runs under, from the install the library was loaded
# from: the entry file with a harness_install_patterns line that matches
# dnbg-workflow's directory names it. The environment decides nothing here,
# since a harness started from another's shell inherits that one's variables;
# each entry reads its own variables once the harness is known (decision log
# 2026-12-13, 200-D4).
# DNBG_HARNESS overrides it, for a run from a repo checkout such as the tests.
# A copy no entry claims, a checkout without the override, is Claude's.
harness_name() {
  if [ -n "${DNBG_HARNESS:-}" ]; then echo "$DNBG_HARNESS"; return; fi
  local dir entry patterns pattern
  dir="$(cd "$LIB_HARNESS_DIR/.." && pwd -P)/"
  for entry in "$LIB_HARNESS_DIR"/harness/*.sh; do
    # shellcheck disable=SC1090  # each entry file in turn
    patterns=$(. "$entry" >/dev/null 2>&1; harness_install_patterns 2>/dev/null) || continue
    while IFS= read -r pattern; do
      [ -n "$pattern" ] || continue
      # shellcheck disable=SC2254  # each line is a pattern
      case "$dir" in $pattern*) basename "$entry" .sh; return ;; esac
    done <<<"$patterns"
  done
  echo claude
}

HARNESS=$(harness_name)
case "$HARNESS" in
  *[!a-z0-9-]*|'') HARNESS=unknown ;;
esac
if [ -f "$LIB_HARNESS_DIR/harness/$HARNESS.sh" ]; then
  # shellcheck source=./harness/claude.sh
  . "$LIB_HARNESS_DIR/harness/$HARNESS.sh"
  HARNESS_SUPPORTED=1
else
  HARNESS_SUPPORTED=
  harness_session_id() { :; }
  harness_root_session_id() { :; }
  harness_claim_id() { :; }
  harness_client_version() { :; }
  harness_client_floor() { :; }
fi
declare -F harness_hooks_ready >/dev/null || harness_hooks_ready() { :; }
declare -F harness_setup_checks >/dev/null || harness_setup_checks() { :; }

# --- phrases -------------------------------------------------------------------
#
# A shared script prints a harness-specific phrase only through harness_phrase,
# and builds its sentence around it. Each key is the fragment that differs.

# The wording for a harness detected but not ported, which has no entry file.
# Its keys are the key set every entry file answers.
harness_phrase_neutral() {  # <key> [args]
  case "${1:-}" in
    handoff) echo 'open a fresh session' ;;
    skill)  # <name> [md]
      if [ "${3:-}" = md ]; then echo "the \`$2\` skill"; else echo "the $2 skill"; fi ;;
    client-too-old)  # <floor> <version>
      echo "dnbg needs version $2 or newer of this harness, and this is $3." ;;
    client-update) echo 'Update this harness to the floor version or newer.' ;;
    sandbox-git-config)
      echo "this harness's sandbox may refuse a write to a .git/config, or any write outside the directories it allows" ;;
    *) return 1 ;;
  esac
}

# The phrase for <key> on this harness. A key it does not answer prints nothing
# on stdout, names the key on stderr, and returns 1.
harness_phrase() {  # <key> [args]
  local phrase
  if [ -n "$HARNESS_SUPPORTED" ]; then
    phrase=$(harness_phrase_entry "$@")
  else
    phrase=$(harness_phrase_neutral "$@")
  fi || { echo "harness_phrase: no phrase '${1:-}' on $HARNESS" >&2; return 1; }
  printf '%s\n' "$phrase"
}

# A session id usable as one path segment, or nothing.
harness_safe_id() {  # <id>
  case "${1:-}" in
    ''|.|..|*[!A-Za-z0-9._-]*) return 1 ;;
  esac
  printf '%s\n' "$1"
}

# dnbg's state directory for <session> (default: this session), which nothing
# outside dnbg writes. Prints nothing and returns 1 without a usable id.
harness_state_dir() {  # [session]
  local id
  id=$(harness_safe_id "${1-$(harness_session_id)}") || return 1
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/dnbg-plugins/$HARNESS/$id"
}

# The process group of the process that ran this hook, the parent of the
# adapter that sources this file; nothing when `ps` cannot say. Herdr reports a
# terminal's foreground pid as the leader of its foreground group, so for a
# hook run from that group this equals it (decision 292-D3).
harness_hook_group() {
  ps -o pgid= -p "$PPID" 2>/dev/null | tr -d ' '
}

# --- hook liveness records ----------------------------------------------------
#
# Every hook records that it ran, in its session's state directory. The shell
# pre-tool hook also records the command it was shown, as one new file under
# `calls/<key>/`, an unclaimed run; nothing is ever updated in place, so calls
# that overlap in one session need no lock. `harness_hooks_live` claims a run by
# renaming it to name the call's shell process.

# The key a command's runs are filed under.
harness_command_key() {  # <command>
  if command -v sha256sum >/dev/null 2>&1; then
    printf '%s' "$1" | sha256sum | cut -c1-64
  else
    printf '%s' "$1" | shasum -a 256 | cut -c1-64
  fi
}

# Writing is also when the garbage goes: session directories untouched for
# three days, and this session's unclaimed runs over a day old. No approval
# wait reaches a day, so that clock only bounds how long a run left by a call
# that never reached its shell can be claimed by an identical later command.
harness_sweep() {  # <state-dir>
  find "${1%/*}" -mindepth 1 -maxdepth 1 -type d -mtime +3 -exec rm -rf {} + 2>/dev/null || true
  [ -d "$1/calls" ] && find "$1/calls" -type f -name 'run.*' -mtime +0 -delete 2>/dev/null
  return 0
}

harness_record_hook() {  # <session> <hook-name>
  local dir
  dir=$(harness_state_dir "$1") || return 0
  mkdir -p "$dir/hooks" 2>/dev/null || return 0
  touch "$dir" "$dir/hooks/$2" 2>/dev/null || true
}

harness_record_call() {  # <session> <command>
  local dir calls
  dir=$(harness_state_dir "$1") || return 0
  calls="$dir/calls/$(harness_command_key "$2")"
  mkdir -p "$calls" 2>/dev/null || return 0
  mktemp "$calls/run.XXXXXX" >/dev/null 2>&1 || return 0
  touch "$dir" 2>/dev/null || true
  harness_sweep "$dir"
}

# Did dnbg's shell hook run for the call this process belongs to? Only the
# entry scripts ask, claim-issue.sh and as-role.sh's role writes, and only with
# a session id. No clock: an approval prompt or a long command earlier in the
# call can sit between the hook and this check for any length of time.
#
# Passes when the call's command has a run already claimed by this shell
# process, or claims one now. A rename is atomic, so of two checks racing for
# one run, one wins and the other tries the next.
#
# Prints nothing and returns 0 when live or when there is no session id.
# Otherwise prints a reason and a line saying what to do, and returns 1: the
# harness's own from harness_hooks_ready, checked first, or
#   hooks-not-live      no run left for this command
#   state-not-writable  a run is there, but this call cannot rename it
#   unreadable-command  the shell's argv is not in the shape this harness's
#                       entry expects
harness_hooks_live() {
  local dir cmd calls run found='' CALL_PID CALL_START CALL_COMMANDS=()
  dir=$(harness_state_dir) || return 0
  [ -n "$HARNESS_SUPPORTED" ] || return 0
  harness_hooks_ready || return 1
  if ! harness_call_shell; then
    echo unreadable-command
    echo "dnbg cannot read this harness's command line ($HARNESS), so it cannot check that its hooks ran. Update dnbg; the hooks themselves are not the problem."
    return 1
  fi
  for cmd in "${CALL_COMMANDS[@]}"; do
    calls="$dir/calls/$(harness_command_key "$cmd")"
    [ -e "$calls/claimed-$CALL_PID-$CALL_START" ] && return 0
  done
  for cmd in "${CALL_COMMANDS[@]}"; do
    calls="$dir/calls/$(harness_command_key "$cmd")"
    for run in "$calls"/run.*; do
      [ -e "$run" ] || continue
      mv "$run" "$calls/claimed-$CALL_PID-$CALL_START" 2>/dev/null && return 0
      [ ! -e "$run" ] || found=1
    done
  done
  if [ -n "$found" ]; then
    echo state-not-writable
    echo "dnbg's hooks ran for this command, but this call cannot write to $dir, as in a sandbox that blocks it. Allow writes there, then run the command again."
    return 1
  fi
  echo hooks-not-live
  echo "dnbg's hooks did not run for this command, so nothing is being enforced. Enable the dnbg-workflow plugin, grant its hooks trust if this harness asks for it, or start a fresh session, then run the command again."
  return 1
}
