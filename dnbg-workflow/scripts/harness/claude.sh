#!/usr/bin/env bash
# Claude Code's entries for lib-harness.sh, which sources this file and
# documents each function's contract.
#
# CLAUDE_CODE_SESSION_ID is documented (https://code.claude.com/docs/en/env-vars);
# the transcript's entry format is not, and changes between Claude Code versions
# (https://code.claude.com/docs/en/sessions), which is why every reader below
# fails with a reason rather than a guessed number. A transcript is found by
# glob rather than by computing the project slug, whose rule is undocumented.

# shellcheck source=../lib-usage.sh
. "$LIB_HARNESS_DIR/lib-usage.sh"

# Claude Code copies an installed plugin to
# <config dir>/plugins/cache/<marketplace>/<plugin>/<version>, the config dir
# being ~/.claude unless CLAUDE_CONFIG_DIR is set. Codex's cache has the same
# shape under its own home, so the patterns name Claude's.
harness_install_patterns() {
  local config=${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}
  [ -d "$config" ] && config=$(cd "$config" && pwd -P)
  printf '%s\n' "$config/plugins/cache/*/dnbg-workflow/" '*/.claude/plugins/cache/*/dnbg-workflow/'
}

harness_session_id() { printf '%s\n' "${CLAUDE_CODE_SESSION_ID:-}"; }

# A subagent sees its parent's session id, so every session in a dispatch tree
# has the root's.
harness_root_session_id() { harness_session_id; }

harness_claim_id() {
  local root
  root=$(harness_root_session_id)
  [ -z "$root" ] || printf '%s\n' "${root:0:8}"
}

harness_plugin_root() {
  if [ -n "${CLAUDE_PLUGIN_ROOT:-}" ]; then printf '%s\n' "$CLAUDE_PLUGIN_ROOT"
  else (cd "$LIB_HARNESS_DIR/.." && pwd)
  fi
}

harness_tool() {  # <capability>
  case "$1" in
    shell) echo Bash ;;
    file-edit) echo 'Edit|Write|NotebookEdit' ;;
    question|fillable-question) echo AskUserQuestion ;;
    notify) echo PushNotification ;;
    *) return 1 ;;
  esac
}

# --- phrases and the client version ---------------------------------------------

harness_phrase_entry() {  # <key> [args]
  case "${1:-}" in
    handoff) echo "run \`/clear\` here" ;;
    skill)  # <name> [md]
      if [ "${3:-}" = md ]; then echo "\`/$2\`"; else echo "/$2"; fi ;;
    client-too-old)  # <floor> <version>
      echo "dnbg needs Claude Code $2 or newer, and this is $3. Run \`claude update\` in a terminal." ;;
    client-update)
      echo "Run \`claude update\` in a terminal, which names the package manager's command on an install it does not update itself." ;;
    sandbox-git-config)
      echo "Claude Code's sandbox refuses every write to a .git/config, and any write outside the directories it allows" ;;
    *) return 1 ;;
  esac
}

# The floors docs/requirements.md states; tests/coupling.bats holds them equal.
CLAUDE_CODE_FLOOR=2.1.207
COMFORTS_FLOOR=2.1.299

# The client running this names its own version in `AI_AGENT`, as
# `claude-code_2-1-311_<kind>` (read from v2.1.197's bundle, observed in a hook
# on v2.1.311). A `claude` on PATH can be a different install, so it is only the
# fallback.
harness_client_version() {
  local raw
  if [[ "${AI_AGENT:-}" =~ ^claude-code_([0-9]+)-([0-9]+)-([0-9]+)_ ]]; then
    echo "${BASH_REMATCH[1]}.${BASH_REMATCH[2]}.${BASH_REMATCH[3]}"
  elif command -v claude >/dev/null 2>&1; then
    raw=$(claude --version 2>/dev/null </dev/null || true)
    if [[ "$raw" =~ ^([0-9]+\.[0-9]+\.[0-9]+) ]]; then echo "${BASH_REMATCH[1]}"; fi
  fi
}

# `dnbg-comforts`' higher floor while that plugin is installed for the user or
# for this project, which is `CLAUDE_PROJECT_DIR` or else the working directory.
harness_client_floor() {
  if command -v jq >/dev/null 2>&1 && jq -e --arg p "${CLAUDE_PROJECT_DIR:-$PWD}" '
      any(.plugins | to_entries[] | select(.key | startswith("dnbg-comforts@")) | .value[]?;
          .scope == "user" or .projectPath == $p)' \
      "${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}/plugins/installed_plugins.json" >/dev/null 2>&1; then
    echo "$COMFORTS_FLOOR"
  else
    echo "$CLAUDE_CODE_FLOOR"
  fi
}

# A dispatched agent's id, as the Agent tool returns it, is letters and digits.
harness_agent_id() {  # <id>
  case "$1" in
    ''|*[!A-Za-z0-9]*) echo 'letters and digits'; return 1 ;;
  esac
}

# A subagent's hook input carries `agent_id`; the main session's does not.
harness_hook_dispatched() {  # <hook-json>
  if [ -n "$(printf '%s' "$1" | jq -r '.agent_id // empty')" ]; then echo 1; else echo 0; fi
}

# --- context size ---------------------------------------------------------------
#
# input_tokens + cache_read_input_tokens + cache_creation_input_tokens from the
# `message.usage` of the transcript's last entry that has `type == "assistant"`
# and carries a numeric `input_tokens`. In the session's own transcript that
# entry must also not be `isSidechain`. With an agent id, the transcript is that
# subagent's, `<session-id>/subagents/agent-<id>.jsonl`, where every entry is
# `isSidechain`, so none is passed over for it. An absent cache field counts 0.
# A subagent sees its parent's session id, so without an agent id this is the
# main session's size. Of several matching transcripts the most recently
# written is read.
harness_context_size() {  # [agent]
  local projects sidechain transcript tokens matches=()
  [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] || { echo "result=UNKNOWN reason=no-session-id"; return 0; }
  projects="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"
  shopt -s nullglob
  if [ -n "${1:-}" ]; then
    matches=("$projects"/*/"$CLAUDE_CODE_SESSION_ID"/subagents/agent-"$1".jsonl)
    sidechain=true
  else
    matches=("$projects"/*/"$CLAUDE_CODE_SESSION_ID".jsonl)
    sidechain=false
  fi
  shopt -u nullglob
  [ "${#matches[@]}" -gt 0 ] || { echo "result=UNKNOWN reason=no-transcript"; return 0; }
  # shellcheck disable=SC2012  # The names are paths this function globbed, not input.
  transcript=$(ls -t "${matches[@]}" | head -n 1)

  # Read from the end, so the cost is the lines after the entry, not the run's
  # whole history, and a bad line before the entry is never reached.
  # Classified by its output, not its status: jq stops at the first match, which
  # can end the reversal on SIGPIPE, and an error prints nothing, which is parse.
  tokens=$( { if command -v tac >/dev/null; then tac "$transcript"; else tail -r "$transcript"; fi; } \
    | jq -n -R -r --argjson sidechain "$sidechain" '
    first(inputs
      | (try fromjson catch null)
      | if type != "object" then error("not an object")
        elif .type == "assistant" and ($sidechain or .isSidechain != true)
             and (try .message.usage.input_tokens catch null | type) == "number"
        then .message.usage
             | .input_tokens + (.cache_read_input_tokens // 0)
               + (.cache_creation_input_tokens // 0)
        else empty end)
    // "none"' 2>/dev/null) || true

  case "$tokens" in
    none) echo "result=UNKNOWN reason=no-usage" ;;
    ''|*[!0-9]*) echo "result=UNKNOWN reason=parse" ;;
    *) echo "result=OK tokens=$tokens" ;;
  esac
}

# --- usage ----------------------------------------------------------------------
#
# Greps `<config>/projects/*/<session-id>.jsonl`, the session's main transcript,
# and every `<session-id>/subagents/*.jsonl` beside it, and goes on only when
# exactly one file holds the nonce; several lines of one file are one match,
# since a transcript repeats a tool result in later entries. A dispatched agent
# sees its parent's session id, so the nonce, not the session id, is what tells
# its own transcript from its parent's.
#
# Found in the main transcript, the counts total it and every subagent
# transcript under it, then one child line per subagent transcript, read from
# its `agent-<id>.meta.json`. Found under `subagents/`, that transcript alone,
# with that meta file's `agentType`. Counts are lib-usage.sh's, per transcript,
# summed with no dedup across files.

_claude_counts() {  # <transcript> -> its five counts, space-separated, or fails
  local line kv counts=()
  line=$(usage_tally "$1")
  [[ $line == "result=OK "* ]] || return 1
  for kv in ${line#result=OK }; do counts+=("${kv#*=}"); done
  echo "${counts[*]}"
}

_claude_meta() {  # <transcript> -> its meta file's agentType, spawnDepth and parent, tab-separated
  jq -e -r '
    select((.agentType | type) == "string" and (.agentType | test("^[^\\s=]+$"))
           and (.spawnDepth | type) == "number" and .spawnDepth == (.spawnDepth | floor))
    | [.agentType, .spawnDepth, (.parentAgentId // "session")] | @tsv
  ' "${1%.jsonl}.meta.json" 2>/dev/null
}

_claude_fields() {  # <r> <i> <cw> <cr> <o> -> the counts as result-line fields
  echo "requests=$1 input=$2 cache_write=$3 cache_read=$4 output=$5"
}

harness_session_usage() {  # <nonce>
  local nonce=$1 main f hit scope m c sub r i cw cr o agent depth parent id
  local mains=() files=() hits=() children=()
  [ -n "${CLAUDE_CODE_SESSION_ID:-}" ] || { echo "result=UNKNOWN reason=no-session-id"; return 0; }

  shopt -s nullglob
  mains=("${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"$CLAUDE_CODE_SESSION_ID".jsonl)
  if [ "${#mains[@]}" -eq 0 ]; then shopt -u nullglob; echo "result=UNKNOWN reason=no-transcript"; return 0; fi
  for main in "${mains[@]}"; do
    files+=("$main" "${main%.jsonl}"/subagents/*.jsonl)
  done
  shopt -u nullglob

  while IFS= read -r f; do hits+=("$f"); done < <(grep -lF -- "$nonce" "${files[@]}" || true)
  [ "${#hits[@]}" -gt 0 ] || { echo "result=UNKNOWN reason=no-match"; return 0; }
  [ "${#hits[@]}" -eq 1 ] || { echo "result=UNKNOWN reason=ambiguous"; return 0; }
  hit=${hits[0]}
  scope=self
  for main in "${mains[@]}"; do [ "$hit" != "$main" ] || scope=session; done

  if [ "$scope" = self ]; then
    m=$(_claude_meta "$hit") || { echo "result=UNKNOWN reason=parse"; return 0; }
    c=$(_claude_counts "$hit") || { echo "result=UNKNOWN reason=parse"; return 0; }
    # shellcheck disable=SC2086  # the counts are five words by construction
    echo "result=OK scope=self agent=${m%%$'\t'*} $(_claude_fields $c)"
    return 0
  fi

  local R I CW CR O
  c=$(_claude_counts "$hit") || { echo "result=UNKNOWN reason=parse"; return 0; }
  read -r R I CW CR O <<< "$c"
  shopt -s nullglob
  for sub in "${hit%.jsonl}"/subagents/*.jsonl; do
    m=$(_claude_meta "$sub") || { shopt -u nullglob; echo "result=UNKNOWN reason=parse"; return 0; }
    c=$(_claude_counts "$sub") || { shopt -u nullglob; echo "result=UNKNOWN reason=parse"; return 0; }
    read -r r i cw cr o <<< "$c"
    R=$((R + r)); I=$((I + i)); CW=$((CW + cw)); CR=$((CR + cr)); O=$((O + o))
    IFS=$'\t' read -r agent depth parent <<< "$m"
    id=$(basename "$sub" .jsonl); id=${id#agent-}
    children+=("$depth"$'\t'"$id"$'\t'"child=$agent id=$id depth=$depth parent=$parent $(_claude_fields "$r" "$i" "$cw" "$cr" "$o")")
  done
  shopt -u nullglob

  echo "result=OK scope=session agent=main $(_claude_fields "$R" "$I" "$CW" "$CR" "$O")"
  [ "${#children[@]}" -eq 0 ] || printf '%s\n' "${children[@]}" | sort -t $'\t' -k1,1n -k2,2 | cut -f3
}

# --- the current call's shell process -------------------------------------------
#
# The Bash tool spawns `<shell> -c '<preamble> && eval '\''<command>'\'' && pwd -P
# >| <file>'` as a child of the `claude` process, with each `'` in the command
# written `'"'"'`. That shell is the ancestor whose parent is CLAUDE_PID; where
# CLAUDE_PID is unset, it is the nearest ancestor whose argv has that shape.
# Its argv comes from /proc where there is one, NUL-separated and exact;
# otherwise from `ps`, which on macOS prints a control character as a
# backslash and three octal digits but a backslash as itself. A `\NNN` there is
# either, so both spellings of the command are offered.

DNBG_PROC_ROOT=${DNBG_PROC_ROOT:-/proc}

# The -c script of <pid>'s argv: the argument after the first `zsh`, `bash` or
# `sh` followed by `-c`, so a wrapper in front of the shell, such as a shell
# prefix, still reads. Returns 1 for none, and 3 when it came from `ps`.
_claude_script() {  # <pid>
  local argv=() a i
  if [ -r "$DNBG_PROC_ROOT/$1/cmdline" ]; then
    while IFS= read -r -d '' a; do argv+=("$a"); done < "$DNBG_PROC_ROOT/$1/cmdline"
    for ((i = 0; i + 2 < ${#argv[@]}; i++)); do
      case "${argv[i]##*/}" in
        zsh|bash|sh) [ "${argv[i+1]}" = -c ] && { printf '%s' "${argv[i+2]}"; return 0; } ;;
      esac
    done
    return 1
  fi
  a=$(ps -ww -o command= -p "$1" 2>/dev/null) || return 1
  [[ $a =~ (^|[ /])(zsh|bash|sh)\ -c\  ]] || return 1
  printf '%s' "${a#*"${BASH_REMATCH[0]}"}"
  return 3
}

# <text> with each backslash and three octal digits made the byte they name.
_claude_ps_decode() {  # <text>
  local a=$1 decoded='' ch
  while [[ $a =~ \\([0-7]{3}) ]]; do
    decoded+=${a%%"${BASH_REMATCH[0]}"*}
    printf -v ch '%b' "\\0${BASH_REMATCH[1]}"
    decoded+=$ch
    a=${a#*"${BASH_REMATCH[0]}"}
  done
  printf '%s' "$decoded$a"
}

# The command inside `eval '…'`, its `'"'"'` turned back into `'`. The opening is
# the first ` eval '` not followed by `"'"'`, which inside the quoted command
# would be the tail of an escaped quote.
_claude_unwrap() {  # <script>
  local rest=$1 cmd=''
  while :; do
    case "$rest" in *" eval '"*) ;; *) return 1 ;; esac
    rest=${rest#*" eval '"}
    [ "${rest:0:4}" = "\"'\"'" ] || break
  done
  while :; do
    case "$rest" in *\'*) ;; *) return 1 ;; esac
    cmd+=${rest%%\'*}
    rest=${rest#*\'}
    if [ "${rest:0:4}" = "\"'\"'" ]; then cmd+="'"; rest=${rest:4}; else break; fi
  done
  printf '%s' "$cmd"
}

# Is <pid> the call's shell? Sets SCRIPT and SCRIPT_STATUS for the caller.
_claude_is_call_shell() {  # <pid> <ppid>
  SCRIPT_STATUS=0
  SCRIPT=$(_claude_script "$1"; r=$?; printf x; exit "$r") || SCRIPT_STATUS=$?
  SCRIPT=${SCRIPT%x}
  if [ -n "${CLAUDE_PID:-}" ]; then
    [ "$2" = "$CLAUDE_PID" ]
  else
    [ "$SCRIPT_STATUS" != 1 ] && [[ $SCRIPT == *" eval '"*" && pwd -P >| "* ]]
  fi
}

harness_call_shell() {
  local pid=$$ ppid start cmd SCRIPT SCRIPT_STATUS
  while :; do
    ppid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ') || return 2
    [ -n "$ppid" ] && [ "$ppid" -gt 1 ] 2>/dev/null || return 2
    _claude_is_call_shell "$pid" "$ppid" && break
    pid=$ppid
  done
  [ "$SCRIPT_STATUS" != 1 ] || return 2
  start=$(ps -o lstart= -p "$pid" 2>/dev/null | tr -cd 'A-Za-z0-9') || return 2
  [ -n "$start" ] || return 2
  CALL_COMMANDS=()
  if [ "$SCRIPT_STATUS" = 3 ]; then
    cmd=$(_claude_unwrap "$(_claude_ps_decode "$SCRIPT"; printf x)" && printf x) || return 2
    CALL_COMMANDS+=("${cmd%x}")
  fi
  cmd=$(_claude_unwrap "$SCRIPT" && printf x) || return 2
  [ "${CALL_COMMANDS[0]-}" = "${cmd%x}" ] || CALL_COMMANDS+=("${cmd%x}")
  # shellcheck disable=SC2034  # lib-harness.sh's harness_hooks_live reads them
  CALL_PID=$pid CALL_START=$start
}
