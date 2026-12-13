#!/usr/bin/env bash
# OpenAI Codex CLI's entries for lib-harness.sh, which sources this file and
# documents each function's contract.
#
# Codex sets CODEX_SESSION_ID (the root of the dispatch tree), CODEX_THREAD_ID
# (this agent's own thread) and CODEX_TOOL_CALL_ID in the commands its agent
# runs. A hook gets the root's id on stdin as `session_id`, in a dispatched
# agent too, which adds `agent_id`, its thread (observed on 0.177.3). dnbg runs
# on Codex only outside its sandbox (`--sandbox danger-full-access`): inside,
# a command cannot write `.git`, reach the network or write dnbg's state
# directory (decision log 2026-12-13, 201-D1).

# `codex plugin add` copies a plugin to
# <CODEX_HOME>/plugins/cache/<marketplace>/<plugin>/<version>, CODEX_HOME being
# ~/.codex unless set. Claude Code's cache has the same shape under its own
# config directory, so the patterns name Codex's home.
harness_install_patterns() {
  local home=${CODEX_HOME:-${HOME:-}/.codex}
  [ -d "$home" ] && home=$(cd "$home" && pwd -P)
  printf '%s\n' "$home/plugins/cache/*/dnbg-workflow/" '*/.codex/plugins/cache/*/dnbg-workflow/'
}

# The id a hook is given, the root's, so dnbg's session state is the dispatch
# tree's: a hook in a dispatched agent records where the agent's own entry
# scripts look.
harness_session_id() { printf '%s\n' "${CODEX_SESSION_ID:-}"; }

harness_root_session_id() { printf '%s\n' "${CODEX_SESSION_ID:-}"; }

# Codex's ids are UUIDv7s, whose first eight digits are a timestamp that two
# sessions started within a minute share, so the claim is the random tail.
harness_claim_id() {
  local root
  root=$(harness_root_session_id)
  [ -z "$root" ] || printf '%s\n' "${root: -8}"
}

harness_plugin_root() {
  if [ -n "${PLUGIN_ROOT:-}" ]; then printf '%s\n' "$PLUGIN_ROOT"
  else (cd "$LIB_HARNESS_DIR/.." && pwd)
  fi
}

# The names Codex's hook matchers see. Its question tool is asynchronous, and it
# has no tool the agent calls to notify the operator: `tui.notifications`
# alerts them on approvals and at a turn's end.
harness_tool() {  # <capability>
  case "$1" in
    shell) echo Bash ;;
    file-edit) echo apply_patch ;;
    question) echo 'request_user_input|request_user_input_async' ;;
    *) return 1 ;;
  esac
}

# spawn_agent returns a task path, `/root/<task_name>`, nested for an agent a
# dispatched agent spawns.
harness_agent_id() {  # <id>
  [[ $1 =~ ^/root(/[A-Za-z0-9_-]+)+$ ]] \
    || { echo 'a task path such as /root/<task_name>, as spawn_agent returns'; return 1; }
}

harness_hook_dispatched() {  # <hook-json>
  printf '%s' "$1" | jq -r 'if (.agent_id // "") != "" then 1 else 0 end'
}

# --- phrases and the client version ---------------------------------------------

harness_phrase_entry() {  # <key> [args]
  case "${1:-}" in
    handoff) echo "run \`/new\` here" ;;
    skill)  # <name> [md]
      if [ "${3:-}" = md ]; then echo "the \`$2\` skill"; else echo "the $2 skill"; fi ;;
    client-too-old)  # <floor> <version>
      echo "dnbg needs Codex $2 or newer, and this is $3. Run \`codex update\` in a terminal." ;;
    client-update)
      echo "Run \`codex update\` in a terminal." ;;
    sandbox-git-config)
      echo "Codex's sandbox refuses every write to .git, so dnbg needs Codex started with \`--sandbox danger-full-access\`" ;;
    *) return 1 ;;
  esac
}

# The floor docs/requirements.md states; tests/codex.bats holds them equal.
CODEX_FLOOR=0.177.3

# Codex names its version in CODEX_VERSION in every command it runs (observed on
# 0.177.3). A `codex` on PATH can be a different install, so it is the fallback.
harness_client_version() {
  local raw
  if [[ "${CODEX_VERSION:-}" =~ ^([0-9]+\.[0-9]+\.[0-9]+) ]]; then
    echo "${BASH_REMATCH[1]}"
  elif command -v codex >/dev/null 2>&1; then
    raw=$(codex --version 2>/dev/null </dev/null || true)
    if [[ "$raw" =~ ([0-9]+\.[0-9]+\.[0-9]+) ]]; then echo "${BASH_REMATCH[1]}"; fi
  fi
}

harness_client_floor() { echo "$CODEX_FLOOR"; }

# --- context size and usage -----------------------------------------------------
#
# Each thread has a rollout, <CODEX_HOME>/sessions/<yyyy>/<mm>/<dd>/
# rollout-<time>-<thread id>.jsonl, whose first line is its `session_meta`: a
# dispatched agent's carries the root's `session_id`, its own `id` and
# `agent_path`, and `subagent_history_start_ordinal`, the first entry that is
# its own rather than copied from the parent it was forked from. Every entry
# has an `ordinal`. A `token_count` event carries `last_token_usage`, the last
# request's; a `token_usage_record`, one per request, its `usage` and
# `thread_id` (observed on 0.177.3).

_codex_sessions() { printf '%s\n' "${CODEX_HOME:-${HOME:-}/.codex}/sessions"; }

_codex_rollout() {  # <thread-id>
  local id
  id=$(harness_safe_id "$1") || return 1
  find "$(_codex_sessions)" -name "rollout-*-$id.jsonl" -type f 2>/dev/null | head -n 1
}

# A dispatched agent's rollout, by its task path. Its thread id is a UUIDv7
# later than the root's, so only rollouts whose name sorts after the root's are
# read, and of those only the first line.
_codex_agent_rollout() {  # <task-path>
  local root=${CODEX_SESSION_ID:-} f id
  [ -n "$root" ] || return 1
  while IFS= read -r f; do
    id=${f##*/}; id=${id%.jsonl}; id=${id: -36}
    [[ "$id" > "$root" ]] || continue
    head -n 1 "$f" | jq -e --arg r "$root" --arg a "$1" \
      '.payload | .session_id == $r and .agent_path == $a' >/dev/null 2>&1 \
      && { printf '%s\n' "$f"; return 0; }
  done < <(find "$(_codex_sessions)" -name 'rollout-*.jsonl' -type f 2>/dev/null)
  return 1
}

# The last request's input tokens, cached ones included, from the last
# `token_count` event that is the thread's own. Without an agent, this thread's.
harness_context_size() {  # [agent]
  local rollout tokens
  if [ -n "${1:-}" ]; then
    [ -n "${CODEX_SESSION_ID:-}" ] || { echo "result=UNKNOWN reason=no-session-id"; return 0; }
    rollout=$(_codex_agent_rollout "$1") || rollout=
  else
    [ -n "${CODEX_THREAD_ID:-}" ] || { echo "result=UNKNOWN reason=no-session-id"; return 0; }
    rollout=$(_codex_rollout "$CODEX_THREAD_ID") || rollout=
  fi
  [ -n "$rollout" ] && [ -f "$rollout" ] || { echo "result=UNKNOWN reason=no-transcript"; return 0; }
  # A running thread's last line can be half written, so a line that does not
  # parse is passed over.
  tokens=$(jq -n -R -r '
    [inputs | (try fromjson catch null) | objects] as $e
    | ($e[0].payload.subagent_history_start_ordinal // 0) as $own
    | [$e[] | select(.type == "event_msg" and .payload.type == "token_count"
                     and (.ordinal // 0) >= $own)
       | .payload.info.last_token_usage.input_tokens][-1]
    | if . == null then "none" elif type == "number" then . else "parse" end
  ' < "$rollout" 2>/dev/null) || true
  case "$tokens" in
    none) echo "result=UNKNOWN reason=no-usage" ;;
    ''|*[!0-9]*) echo "result=UNKNOWN reason=parse" ;;
    *) echo "result=OK tokens=$tokens" ;;
  esac
}

# This thread's own rollout, when it holds the nonce: the root's as
# `scope=session agent=main`, a dispatched agent's as `scope=self
# agent=dispatched`. The counts are the thread's own requests, its
# `token_usage_record`s; a root's leave out the agents it dispatched, which
# have rollouts of their own, so there are no child lines. Codex counts cached
# tokens inside `input_tokens`, so `input` is the uncached rest.
harness_session_usage() {  # <nonce>
  local rollout line
  [ -n "${CODEX_THREAD_ID:-}" ] || { echo "result=UNKNOWN reason=no-session-id"; return 0; }
  rollout=$(_codex_rollout "$CODEX_THREAD_ID") && [ -n "$rollout" ] \
    || { echo "result=UNKNOWN reason=no-transcript"; return 0; }
  grep -qF -- "$1" "$rollout" || { echo "result=UNKNOWN reason=no-match"; return 0; }
  line=$(jq -n -R -r --arg t "$CODEX_THREAD_ID" '
    def n($k): (.[$k] // 0) | if type == "number" then . else error("parse") end;
    [inputs | (try fromjson catch null) | objects
     | select(.type == "token_usage_record" and .payload.thread_id == $t) | .payload.usage
     | [n("input_tokens") - n("cached_input_tokens"), n("cache_write_input_tokens"),
        n("cached_input_tokens"), n("output_tokens")]]
    | "requests=\(length) input=\(map(.[0]) | add // 0) cache_write=\(map(.[1]) | add // 0) cache_read=\(map(.[2]) | add // 0) output=\(map(.[3]) | add // 0)"
  ' < "$rollout" 2>/dev/null) || line=
  [[ $line =~ ^requests=[0-9]+\ input=[0-9]+\ cache_write=[0-9]+\ cache_read=[0-9]+\ output=[0-9]+$ ]] \
    || { echo "result=UNKNOWN reason=parse"; return 0; }
  if [ "${CODEX_SESSION_ID:-}" = "$CODEX_THREAD_ID" ]; then
    echo "result=OK scope=session agent=main $line"
  else
    echo "result=OK scope=self agent=dispatched $line"
  fi
}

# --- the current call ------------------------------------------------------------
#
# Codex runs a command as `<shell> -lc <command>`, but a shell whose command is
# one simple command execs it, so the argv is gone, and `ps` is refused inside
# Codex's sandbox. What every command gets instead is CODEX_TOOL_CALL_ID, the
# id the shell hook is given as `tool_use_id` (observed on 0.177.3;
# tests/fixtures/harness/codex-call.json is a real pair). The hook adapter files
# the command it was shown under that id, `codex-calls/<id>` in the state
# directory, and the claim names the call by it. With no file there the hook
# did not run, which leaves no command to claim a run for.
harness_call_shell() {
  local id=${CODEX_TOOL_CALL_ID:-} dir
  [[ $id =~ ^[A-Za-z0-9_.-]+$ ]] || return 2
  CALL_COMMANDS=()
  dir=$(harness_state_dir) || return 2
  if [ -f "$dir/codex-calls/$id" ]; then
    CALL_COMMANDS=("$(cat "$dir/codex-calls/$id"; printf x)")
    CALL_COMMANDS=("${CALL_COMMANDS[0]%x}")
  fi
  # shellcheck disable=SC2034  # lib-harness.sh's harness_hooks_live reads them
  CALL_PID=$id CALL_START=codex
}

# --- what stops Codex running dnbg's hooks ---------------------------------------
#
# Codex skips a hook it does not trust, silently, and an update to dnbg revokes
# the trust of every hook, since it covers a hash of every file in the installed
# plugin (decision log 2026-12-13, Q8). A command in Codex's sandbox sees
# CODEX_SANDBOX; there neither the trust nor anything else dnbg needs can be
# read (201-D1). Both are scripts/codex-config.sh's to read.
harness_hooks_ready() {
  local out
  if [ -n "${CODEX_SANDBOX:-}" ]; then
    echo codex-sandboxed
    echo "This command ran in Codex's sandbox, where dnbg cannot write .git, reach GitHub or keep its state. Start Codex with \`--sandbox danger-full-access\`; $(harness_phrase skill dnbg-workflow:setup md) can make that the default."
    return 1
  fi
  out=$("$LIB_HARNESS_DIR/codex-config.sh" hooks 2>&1) || true
  case "$out" in
    "result=OK untrusted=0 disabled=0 "*) return 0 ;;
    "result=OK untrusted="*)
      echo hooks-untrusted
      echo "Codex does not trust all of dnbg's hooks, so it skips them; every dnbg update revokes that trust. Run $(harness_phrase skill dnbg-workflow:setup md) again, which grants it, then start a fresh session."
      ;;
    *)
      echo hooks-trust-unknown
      echo "dnbg could not ask Codex whether it trusts dnbg's hooks (${out:-no answer}). Run $(harness_phrase skill dnbg-workflow:setup md) again, then start a fresh session."
      ;;
  esac
  return 1
}

# setup-check.sh's lines for Codex: the sandbox this command ran in, and the
# trust of dnbg's hooks.
harness_setup_checks() {
  local out
  if [ -n "${CODEX_SANDBOX:-}" ]; then
    echo "check=codex-sandbox state=open sandbox=$CODEX_SANDBOX"
    echo "check=codex-trust state=unknown"
    return 0
  fi
  echo "check=codex-sandbox state=ok"
  out=$("$LIB_HARNESS_DIR/codex-config.sh" hooks 2>/dev/null) || true
  case "$out" in
    "result=OK untrusted=0 disabled=0 "*) echo "check=codex-trust state=ok" ;;
    "result=OK untrusted="*) echo "check=codex-trust state=open ${out#result=OK }" ;;
    *) echo "check=codex-trust state=unknown" ;;
  esac
}
