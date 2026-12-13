#!/usr/bin/env bash
# Google Antigravity CLI's (agy's) entries for lib-harness.sh, which sources
# this file and documents each function's contract.
#
# agy sets ANTIGRAVITY_CONVERSATION_ID and ANTIGRAVITY_ROOT_CONVERSATION_ID in
# the commands its agent runs; a hook gets them on stdin as `conversationId` and
# `rootConversationId`. A dispatched agent has a conversation of its own, under
# its root's.

# `agy plugin install` copies a plugin to <home>/.gemini/config/plugins/<plugin>,
# and a workspace's plugins sit in its .agents/plugins/<plugin>.
harness_install_patterns() {
  printf '%s\n' '*/.gemini/config/plugins/dnbg-workflow/' '*/.agents/plugins/dnbg-workflow/'
}

harness_session_id() { printf '%s\n' "${ANTIGRAVITY_CONVERSATION_ID:-}"; }

# A dispatched agent has a conversation of its own under its root's.
harness_root_session_id() {
  printf '%s\n' "${ANTIGRAVITY_ROOT_CONVERSATION_ID:-${ANTIGRAVITY_CONVERSATION_ID:-}}"
}
harness_claim_id() {
  local root
  root=$(harness_root_session_id)
  [ -z "$root" ] || printf '%s\n' "${root:0:8}"
}

harness_plugin_root() {
  if [ -n "${PLUGIN_ROOT:-}" ]; then printf '%s\n' "$PLUGIN_ROOT"
  else (cd "$LIB_HARNESS_DIR/.." && pwd)
  fi
}

# The names agy's hook matchers see. agy has no tool the agent calls to notify
# the operator: its `notifications` setting alerts them itself.
harness_tool() {  # <capability>
  case "$1" in
    shell) echo run_command ;;
    file-edit) echo 'write_file|edit_file' ;;
    question) echo ask_question ;;
    *) return 1 ;;
  esac
}

# A dispatched agent's id is its conversation id, a UUID.
harness_agent_id() {  # <id>
  [[ $1 =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] \
    || { echo 'a conversation id, a lowercase UUID'; return 1; }
}

harness_hook_dispatched() {  # <hook-json>
  printf '%s' "$1" | jq -r '
    if (.rootConversationId // "") != "" and .rootConversationId != .conversationId
    then 1 else 0 end'
}

# --- phrases and the client version ---------------------------------------------

harness_phrase_entry() {  # <key> [args]
  case "${1:-}" in
    handoff) echo "run \`/new\` here" ;;
    skill)  # <name> [md]
      if [ "${3:-}" = md ]; then echo "the \`$2\` skill"; else echo "the $2 skill"; fi ;;
    client-too-old)  # <floor> <version>
      echo "dnbg needs agy $2 or newer, and this is $3. Run \`agy update\` in a terminal, or \`brew upgrade --cask antigravity-cli\` where Homebrew installed it." ;;
    client-update)
      echo "Run \`agy update\` in a terminal, or \`brew upgrade --cask antigravity-cli\` where Homebrew installed it." ;;
    sandbox-git-config)
      echo "agy's sandbox (\`--sandbox\`) may refuse a write to a .git/config, or any write outside the directories it allows" ;;
    *) return 1 ;;
  esac
}

# The floor docs/requirements.md states; tests/agy.bats holds them equal.
AGY_FLOOR=1.5.30

harness_client_version() {
  local raw
  command -v agy >/dev/null 2>&1 || return 0
  raw=$(agy --version 2>/dev/null </dev/null || true)
  if [[ "$raw" =~ ([0-9]+\.[0-9]+\.[0-9]+) ]]; then echo "${BASH_REMATCH[1]}"; fi
}

harness_client_floor() { echo "$AGY_FLOOR"; }

# --- context size and usage -----------------------------------------------------
#
# A conversation's transcript_full.jsonl, under agy's app data directory: one
# step per line, each model response a `PLANNER_RESPONSE` step carrying
# `input_tokens`, `cache_read_tokens` and `output_tokens` (observed on 1.5.30).
# A dispatched agent has a conversation of its own, so its transcript holds its
# own steps only. agy records no context-window size; the handoff sizes are
# token counts and need none.

_agy_transcript() {  # <conversation-id>
  local id
  id=$(harness_safe_id "$1") || return 1
  printf '%s\n' "${ANTIGRAVITY_APP_DATA_DIR:-$HOME/.gemini/antigravity-cli}/brain/$id/.system_generated/logs/transcript_full.jsonl"
}

# The last model response's input_tokens + cache_read_tokens. With an agent
# id, which on agy is the dispatched agent's conversation id, that transcript.
# A line that does not parse is passed over: a running conversation's last
# line can be half written.
harness_context_size() {  # [agent]
  local id=${1:-${ANTIGRAVITY_CONVERSATION_ID:-}} transcript tokens
  [ -n "$id" ] || { echo "result=UNKNOWN reason=no-session-id"; return 0; }
  transcript=$(_agy_transcript "$id") && [ -f "$transcript" ] \
    || { echo "result=UNKNOWN reason=no-transcript"; return 0; }
  # awk ends a half-written last line, so reversing keeps it a line of its own.
  tokens=$(awk 1 "$transcript" | { if command -v tac >/dev/null; then tac; else tail -r; fi; } \
    | jq -n -R -r '
    first(inputs
      | (try fromjson catch null)
      | if type == "object" and .type == "PLANNER_RESPONSE" and (.input_tokens | type) == "number"
        then .input_tokens + (.cache_read_tokens // 0)
        else empty end)
    // "none"' 2>/dev/null) || true
  case "$tokens" in
    none) echo "result=UNKNOWN reason=no-usage" ;;
    ''|*[!0-9]*) echo "result=UNKNOWN reason=parse" ;;
    *) echo "result=OK tokens=$tokens" ;;
  esac
}

# The calling conversation's own transcript, when it holds the nonce: the main
# conversation's as `scope=session agent=main`, a dispatched agent's as
# `scope=self agent=dispatched`. agy records no agent type in the transcript,
# and a main conversation's counts leave out its subagents' conversations, so
# there are no child lines. agy reports no cache writes, so cache_write is 0.
harness_session_usage() {  # <nonce>
  local transcript line
  [ -n "${ANTIGRAVITY_CONVERSATION_ID:-}" ] || { echo "result=UNKNOWN reason=no-session-id"; return 0; }
  transcript=$(_agy_transcript "$ANTIGRAVITY_CONVERSATION_ID") && [ -f "$transcript" ] \
    || { echo "result=UNKNOWN reason=no-transcript"; return 0; }
  grep -qF -- "$1" "$transcript" || { echo "result=UNKNOWN reason=no-match"; return 0; }
  line=$(jq -n -R -r '
    def count($s; $k): ($s[$k] // 0) | if type == "number" then . else error("parse") end;
    [inputs | (try fromjson catch error("parse"))
     | if type != "object" then error("parse") else . end
     | select(.type == "PLANNER_RESPONSE")
     | [count(.; "input_tokens"), count(.; "cache_read_tokens"), count(.; "output_tokens")]]
    | "requests=\(length) input=\(map(.[0]) | add // 0) cache_write=0 cache_read=\(map(.[1]) | add // 0) output=\(map(.[2]) | add // 0)"
  ' < "$transcript" 2>/dev/null) || line=
  [[ $line =~ ^requests=[0-9]+\ input=[0-9]+\ cache_write=0\ cache_read=[0-9]+\ output=[0-9]+$ ]] \
    || { echo "result=UNKNOWN reason=parse"; return 0; }
  if [ "${ANTIGRAVITY_ROOT_CONVERSATION_ID:-$ANTIGRAVITY_CONVERSATION_ID}" = "$ANTIGRAVITY_CONVERSATION_ID" ]; then
    echo "result=OK scope=session agent=main $line"
  else
    echo "result=OK scope=self agent=dispatched $line"
  fi
}

# --- the current call ------------------------------------------------------------
#
# agy runs `run_command` in its own process, so no shell process carries the
# command. Every command it runs gets ANTIGRAVITY_SOURCE_METADATA instead: the
# call's tool-call id, which the hook sees as `toolCall.id`, its step index, and
# `argumentsJson` holding the `CommandLine` the hook was shown (observed on
# 1.5.30; tests/fixtures/harness/agy-source-metadata.json is a real value). The
# claim names the call by tool-call id and step index, in place of a pid and
# start time.
harness_call_shell() {
  local fields=()
  [ -n "${ANTIGRAVITY_SOURCE_METADATA:-}" ] || return 2
  while IFS= read -r -d '' f; do fields+=("$f"); done < <(
    printf '%s' "$ANTIGRAVITY_SOURCE_METADATA" | jq -j '
      .tool | [.toolCall.id, .stepIndex, (.toolCall.argumentsJson | fromjson | .CommandLine)]
      | if (.[0] | type) == "string" and (.[0] | test("^[A-Za-z0-9_.-]+$"))
           and (.[1] | type) == "number" and (.[2] | type) == "string"
        then map(tostring + "\u0000") | add else error("shape") end' 2>/dev/null)
  [ "${#fields[@]}" -eq 3 ] || return 2
  # shellcheck disable=SC2034  # lib-harness.sh's harness_hooks_live reads them
  CALL_PID=${fields[0]} CALL_START=${fields[1]} CALL_COMMANDS=("${fields[2]}")
}
