#!/usr/bin/env bash
# Google Antigravity CLI's (agy's) entries for lib-harness.sh, which sources
# this file and documents each function's contract.
#
# agy sets ANTIGRAVITY_CONVERSATION_ID and ANTIGRAVITY_ROOT_CONVERSATION_ID in
# the commands its agent runs; a hook gets them on stdin as `conversationId` and
# `rootConversationId`. A dispatched agent has a conversation of its own, under
# its root's.

harness_session_id() { printf '%s\n' "${ANTIGRAVITY_CONVERSATION_ID:-}"; }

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

# The floor docs/requirements.md states; tests/coupling.bats holds them equal.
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
# The conversation's transcript_full.jsonl under agy's app data directory: one
# step per line, a model response's usage among its fields. agy records no
# context-window size, so the handoff sizes, already token counts, need none.

_agy_transcript() {  # <conversation-id>
  printf '%s\n' "${AGY_APP_DATA_DIR:-$HOME/.gemini/antigravity-cli}/brain/$1/.system_generated/logs/transcript_full.jsonl"
}

# The last step's usage, input_tokens + cache_read_tokens. With an agent id,
# that conversation's transcript; a dispatched agent has its own conversation.
harness_context_size() {  # [agent]
  local id=${1:-${ANTIGRAVITY_CONVERSATION_ID:-}} transcript tokens
  [ -n "$id" ] || { echo "result=UNKNOWN reason=no-session-id"; return 0; }
  harness_safe_id "$id" >/dev/null || { echo "result=UNKNOWN reason=no-transcript"; return 0; }
  transcript=$(_agy_transcript "$id")
  [ -f "$transcript" ] || { echo "result=UNKNOWN reason=no-transcript"; return 0; }
  tokens=$( { if command -v tac >/dev/null; then tac "$transcript"; else tail -r "$transcript"; fi; } \
    | jq -n -R -r '
    first(inputs
      | (try fromjson catch null)
      | if type != "object" then error("not an object") else . end
      | [.. | objects | select((.input_tokens | type) == "number")] | last // empty
      | .input_tokens + (.cache_read_tokens // 0))
    // "none"' 2>/dev/null) || true
  case "$tokens" in
    none) echo "result=UNKNOWN reason=no-usage" ;;
    ''|*[!0-9]*) echo "result=UNKNOWN reason=parse" ;;
    *) echo "result=OK tokens=$tokens" ;;
  esac
}

harness_session_usage() {  # <nonce>
  echo "result=UNKNOWN reason=unsupported"
}

# --- the current call's shell process -------------------------------------------

harness_call_shell() { return 2; }
