#!/usr/bin/env bash
# opencode's entries for lib-harness.sh, which sources this file and documents
# each function's contract.
#
# The agent's commands see OPENCODE_SESSION_ID, and a subagent runs in a child
# session with an id of its own, so unlike Claude a dispatched agent's id is
# never its parent's. dnbg's opencode wrapper (opencode/plugin.ts) sets
# CLAUDE_PLUGIN_ROOT for the hooks it runs, as Codex does, and
# DNBG_OPENCODE_VERSION and DNBG_CALL_COMMAND on every shell opencode spawns.
#
# Sizes and usage come from opencode's own store, read-only:
# `${XDG_DATA_HOME:-~/.local/share}/opencode/opencode.db`, whose tables are not
# a documented interface (observed on 2.5.1), which is why every reader below
# fails with a reason rather than a guessed number.

# `opencode plugin add` installs the package as an npm dependency, under
# <cache dir>/opencode/npm/<source>/<id>/node_modules/<package name>
# (observed on 2.5.1).
harness_install_patterns() { echo '*/opencode/npm/*/node_modules/dnbg-plugins/dnbg-workflow/'; }

harness_session_id() { printf '%s\n' "${OPENCODE_SESSION_ID:-}"; }

harness_plugin_root() {
  if [ -n "${CLAUDE_PLUGIN_ROOT:-}" ]; then printf '%s\n' "$CLAUDE_PLUGIN_ROOT"
  else (cd "$LIB_HARNESS_DIR/.." && pwd)
  fi
}

# A dispatched agent runs in a child session of its own, so the root is found
# by following `parent_id` up opencode's store from this session (decision log
# 2026-12-13, 199-D4). Without the store, the root is this session, which makes
# a dispatcher's claim read as foreign: closed, not open.
harness_root_session_id() {
  local sid parent hops=0
  sid=$(_opencode_sid "${OPENCODE_SESSION_ID:-}") || return 0
  while [ "$hops" -lt 64 ]; do
    parent=$(_opencode_query "select coalesce(parent_id, '') from session_v2 where id = '$sid';") || break
    _opencode_sid "$parent" >/dev/null || break
    sid=$parent hops=$((hops + 1))
  done
  printf '%s\n' "$sid"
}

# The id's random tail: its head is a time, alike for sessions started close
# together.
harness_claim_id() {
  local root
  root=$(harness_root_session_id)
  [ -z "$root" ] || printf '%s\n' "${root: -8}"
}

# opencode gives the agent no notification tool (parent C13).
harness_tool() {  # <capability>
  case "$1" in
    shell) echo shell ;;
    file-edit) echo 'edit|write|patch' ;;
    question) echo question ;;
    *) return 1 ;;
  esac
}

# --- phrases and the client version ---------------------------------------------

harness_phrase_entry() {  # <key> [args]
  case "${1:-}" in
    handoff) echo "run \`/new\` here" ;;
    skill)  # <name> [md]
      if [ "${3:-}" = md ]; then echo "\`@$2\`"; else echo "@$2"; fi ;;
    client-too-old)  # <floor> <version>
      echo "dnbg needs opencode $2 or newer, and this is $3. Run \`opencode upgrade\` in a terminal." ;;
    client-update) echo "Run \`opencode upgrade\` in a terminal." ;;
    sandbox-git-config)
      echo "a sandbox opencode runs in may refuse a write to a .git/config, or any write outside the directories it allows" ;;
    *) return 1 ;;
  esac
}

# The floor docs/requirements.md states: the version the port was built and
# run on, whose plugin API (`Plugin.define`, `ctx.tool.hook`) the wrapper needs.
OPENCODE_FLOOR=2.5.1

# The running server's version, which the wrapper exports; an `opencode` on
# PATH can be a different install, so it is only the fallback.
harness_client_version() {
  local raw
  if [[ "${DNBG_OPENCODE_VERSION:-}" =~ ^([0-9]+\.[0-9]+\.[0-9]+) ]]; then
    echo "${BASH_REMATCH[1]}"
  elif command -v opencode >/dev/null 2>&1; then
    raw=$(opencode --version 2>/dev/null </dev/null || true)
    if [[ "$raw" =~ ([0-9]+\.[0-9]+\.[0-9]+) ]]; then echo "${BASH_REMATCH[1]}"; fi
  fi
}

harness_client_floor() { echo "$OPENCODE_FLOOR"; }

# A dispatch returns the child session's id (decision log 2026-12-13, 200-D3).
harness_agent_id() {  # <id>
  [[ $1 =~ ^ses_[A-Za-z0-9]+$ ]] || { echo 'an opencode session id, ses_ then letters and digits'; return 1; }
}

# The wrapper's hook input carries the session's parent id, set only on the
# child session a dispatch creates.
harness_hook_dispatched() {  # <hook-json>
  if [ -n "$(printf '%s' "$1" | jq -r '.parent_id // empty')" ]; then echo 1; else echo 0; fi
}

# --- context size and usage -------------------------------------------------------

_opencode_db() { printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/opencode/opencode.db"; }

# One query's rows, fields separated by the unit separator, which `read`
# does not collapse as it does whitespace, or fails. Read-only, so a running server's
# writes are never blocked.
_opencode_query() {  # <sql>
  local db
  db=$(_opencode_db)
  [ -r "$db" ] && command -v sqlite3 >/dev/null 2>&1 || return 1
  sqlite3 -readonly -separator $'\x1f' "$db" "$1" 2>/dev/null
}

# A session id usable inside a quoted SQL literal: opencode's ids are letters,
# digits and `_`.
_opencode_sid() {  # <id>
  case "${1:-}" in
    ''|*[!A-Za-z0-9_]*) return 1 ;;
  esac
  printf '%s\n' "$1"
}

# input + cache.read + cache.write of the session's last assistant message
# with its tokens written, which the message still running a call may not have,
# which is what opencode's `experimental.session.contextUsage` reports as
# `window.measured` (observed on 2.5.1). With an agent id, that subagent's
# session, since a dispatch returns the child session's id.
harness_context_size() {  # [agent]
  local sid row
  sid=$(_opencode_sid "${1:-${OPENCODE_SESSION_ID:-}}") || { echo "result=UNKNOWN reason=no-session-id"; return 0; }
  [ -r "$(_opencode_db)" ] || { echo "result=UNKNOWN reason=no-transcript"; return 0; }
  row=$(_opencode_query "select data from session_message where session_id = '$sid'
    and type = 'assistant' and json_type(data, '$.tokens.input') is not null
    order by seq desc limit 1;") || { echo "result=UNKNOWN reason=parse"; return 0; }
  [ -n "$row" ] || { echo "result=UNKNOWN reason=no-usage"; return 0; }
  row=$(printf '%s' "$row" | jq -r '
    .tokens | if (.input | type) == "number" then
      .input + (.cache.read // 0) + (.cache.write // 0) else "none" end' 2>/dev/null) || row=
  case "$row" in
    none) echo "result=UNKNOWN reason=no-usage" ;;
    ''|*[!0-9]*) echo "result=UNKNOWN reason=parse" ;;
    *) echo "result=OK tokens=$row" ;;
  esac
}

# A session's own counts: its assistant messages, and the token totals opencode
# keeps on the session row. Prints `<agent> <requests> <input> <cache_write>
# <cache_read> <output>`, as _opencode_query separates them, or fails.
_opencode_counts() {  # <session-id>
  _opencode_query "select coalesce(nullif(s.agent, ''), 'main'),
      (select count(*) from session_message m where m.session_id = s.id and m.type = 'assistant'),
      s.tokens_input, s.tokens_cache_write, s.tokens_cache_read, s.tokens_output + s.tokens_reasoning
    from session_v2 s where s.id = '$1';"
}

_opencode_fields() {  # <r> <i> <cw> <cr> <o>
  echo "requests=$1 input=$2 cache_write=$3 cache_read=$4 output=$5"
}

# Every session id is the caller's own here, so the nonce that tells a Claude
# subagent's transcript from its parent's is not needed: a child session is
# `scope=self`, a top-level one `scope=session`, totalling itself and every
# session dispatched under it, with one child line each, by depth then id.
harness_session_usage() {  # <nonce>
  local sid row parent agent r i cw cr o R I CW CR O id depth up children=()
  sid=$(_opencode_sid "${OPENCODE_SESSION_ID:-}") || { echo "result=UNKNOWN reason=no-session-id"; return 0; }
  [ -r "$(_opencode_db)" ] || { echo "result=UNKNOWN reason=no-transcript"; return 0; }
  row=$(_opencode_counts "$sid") || { echo "result=UNKNOWN reason=parse"; return 0; }
  [ -n "$row" ] || { echo "result=UNKNOWN reason=no-match"; return 0; }
  IFS=$'\x1f' read -r agent R I CW CR O <<< "$row"
  parent=$(_opencode_query "select coalesce(parent_id, '') from session_v2 where id = '$sid';") \
    || { echo "result=UNKNOWN reason=parse"; return 0; }
  if [ -n "$parent" ]; then
    echo "result=OK scope=self agent=$agent $(_opencode_fields "$R" "$I" "$CW" "$CR" "$O")"
    return 0
  fi

  # Each descendant with its depth and its parent, breadth first.
  local rows
  rows=$(_opencode_query "with recursive d(id, depth, parent) as (
      select id, 1, parent_id from session_v2 where parent_id = '$sid'
      union all select s.id, d.depth + 1, s.parent_id from session_v2 s join d on s.parent_id = d.id)
    select id, depth, parent from d order by depth, id;") || { echo "result=UNKNOWN reason=parse"; return 0; }
  while IFS=$'\x1f' read -r id depth up; do
    [ -n "$id" ] || continue
    _opencode_sid "$id" >/dev/null || { echo "result=UNKNOWN reason=parse"; return 0; }
    row=$(_opencode_counts "$id") && [ -n "$row" ] || { echo "result=UNKNOWN reason=parse"; return 0; }
    IFS=$'\x1f' read -r agent r i cw cr o <<< "$row"
    R=$((R + r)); I=$((I + i)); CW=$((CW + cw)); CR=$((CR + cr)); O=$((O + o))
    [ "$up" = "$sid" ] && up=session
    children+=("child=$agent id=$id depth=$depth parent=$up $(_opencode_fields "$r" "$i" "$cw" "$cr" "$o")")
  done <<< "$rows"
  echo "result=OK scope=session agent=main $(_opencode_fields "$R" "$I" "$CW" "$CR" "$O")"
  [ "${#children[@]}" -eq 0 ] || printf '%s\n' "${children[@]}"
}

# --- the current call's shell process -------------------------------------------
#
# opencode's shell tool spawns `<shell> +o nomatch -c <command>` as a child of
# its `opencode-pty daemon`. For a single simple command, the usual entry-script
# call, the shell execs it, so the argv no longer holds the command; the pid and
# start time survive the exec, and so does the environment, where the wrapper's
# `create.before` hook put the command as DNBG_CALL_COMMAND (decision log
# 2026-12-13, 199-D3). The call's shell is the ancestor whose parent is the pty
# daemon.

_opencode_is_pty() {  # <pid>
  local cmd
  cmd=$(ps -ww -o command= -p "$1" 2>/dev/null) || return 1
  [[ $cmd =~ (^|/)opencode-pty( |$) ]]
}

harness_call_shell() {
  local pid=$$ ppid start
  while :; do
    ppid=$(ps -o ppid= -p "$pid" 2>/dev/null | tr -d ' ') || return 2
    [ -n "$ppid" ] && [ "$ppid" -gt 1 ] 2>/dev/null || return 2
    _opencode_is_pty "$ppid" && break
    pid=$ppid
  done
  start=$(ps -o lstart= -p "$pid" 2>/dev/null | tr -cd 'A-Za-z0-9') || return 2
  [ -n "$start" ] || return 2
  # Unset, the wrapper did not run for this shell: no command can match a run,
  # so the check reports the hooks as not live.
  # shellcheck disable=SC2034  # lib-harness.sh's harness_hooks_live reads them
  {
    CALL_COMMANDS=()
    [ -z "${DNBG_CALL_COMMAND+x}" ] || CALL_COMMANDS=("$DNBG_CALL_COMMAND")
    CALL_PID=$pid CALL_START=$start
  }
}
