#!/usr/bin/env bash
# agy's hook adapter. The root hooks.json, generated from hook-list.json, runs
# every dnbg hook through it, from the plugin root:
#
#   agy.sh check <name>                       run the check checks/<name>.sh
#   agy.sh run <script> main|dispatched       run a session-start script, in
#                                             that kind of conversation only
#
# Either way it first records that the hook ran, in the session's state
# directory (lib-harness.sh). A check reads the DNBG_HOOK_* variables
# hooks/adapters/claude.sh documents, filled here from agy's stdin.
#
# agy blocks a call only on `{"decision":"deny","reason":…}` on stdout with
# exit 0. Any other exit lets the call through and the model never sees why,
# so this adapter always exits 0, and a check that fails is a deny with a
# reason. Allowing prints nothing: an explicit `allow` would also skip the
# user's permission prompt.
#
# A turn's start is the PreInvocation hook before its first model call, and its
# end the Stop hook. Neither reads a decision, so a check run on them prints
# nothing whatever its exit.

HOOKS=$(cd "$(dirname "$0")/.." && pwd)
# The hook scripts read the plugin root from Claude's variable.
export CLAUDE_PLUGIN_ROOT="${PLUGIN_ROOT:-$(cd "$HOOKS/.." && pwd)}"
# shellcheck source=../../scripts/lib-harness.sh
. "$HOOKS/../scripts/lib-harness.sh"

deny() {  # <reason>
  jq -n -c --arg r "$1" '{decision: "deny", reason: $r}'
  exit 0
}

MODE=${1:-}; NAME=${2:-}
case "$MODE:$NAME" in
  check:*/*|run:*/*|check:|run:) echo "agy.sh: bad hook name '$NAME'" >&2; exit 0 ;;
  check:*|run:*) ;;
  *) echo "usage: agy.sh check <name> | agy.sh run <script> main|dispatched" >&2; exit 0 ;;
esac

# Without jq nothing can be parsed, and every hook lets the call through, as on
# Claude. inject-rules.sh's preflight, which says so there, needs jq here to
# reach the session, so the rules' own entry says it in a fixed step instead.
if ! command -v jq >/dev/null 2>&1; then
  [ "$MODE:$NAME" = run:inject-rules.sh ] && cat <<'EOF'
{"injectSteps":[{"systemMessage":{"systemMessage":"## dnbg-workflow: enforcement is INACTIVE (`jq` is not installed)\n\ndnbg's hooks parse agy's input with `jq`, so none of them can run: edits to tracked files in the main checkout of a covered repo are not blocked, `gh issue create` is not gated, and the always-on rules and this harness's capability block were not loaded. Follow the worktree and issue flows from the skills directly, and install `jq` to restore all of it."}}]}
EOF
  exit 0
fi

# Under any other harness the checks would read agy's input with that one's
# tool names and identities, and let every call through. That happens when the
# copy sits where no harness_install_patterns line of agy's matches, so each
# check is a deny that says where the copy is and how to fix it, and the rules'
# entry says so once per conversation: every conversation runs both of its
# entries, so only the main one speaks.
if [ "$HARNESS" != agy ]; then
  COPY=$(cd "$HOOKS/.." && pwd -P)
  FIX="Install it with \`agy plugin install\`, or, to run it from a repo checkout, set DNBG_HARNESS=agy."
  case "$MODE:$NAME:${3:-}" in
    check:*) deny "dnbg-workflow at $COPY is not where agy installs plugins, so it reads as $HARNESS's copy and its $NAME check cannot run; this call is blocked rather than let through unchecked. $FIX" ;;
    run:inject-rules.sh:main)
      jq -n -c --arg m "## dnbg-workflow: enforcement is INACTIVE (this copy is not agy's install)

dnbg-workflow at \`$COPY\` is not where agy installs plugins, so its hooks read as $HARNESS's: the always-on rules and this harness's capability block were not loaded, and every shell command and file edit is blocked, each with this reason. $FIX" \
        '{injectSteps: [{systemMessage: {systemMessage: $m}}]}' ;;
  esac
  exit 0
fi

INPUT=$(cat)
SESSION=$(printf '%s' "$INPUT" | jq -r '.conversationId // empty' 2>/dev/null)
DISPATCHED=$(harness_hook_dispatched "$INPUT" 2>/dev/null) || DISPATCHED=0

if [ "$MODE" = run ]; then
  case "${3:-}:$DISPATCHED" in
    main:0|dispatched:1) ;;
    *) exit 0 ;;
  esac
  harness_record_hook "$SESSION" "${NAME%.sh}"
  OUT=$(printf '%s' "$INPUT" | "$HOOKS/$NAME" 2>/dev/null) || true
  # A Claude hook script prints its context as plain text, or as JSON with the
  # model's context under hookSpecificOutput.additionalContext and the user's
  # notice as systemMessage. agy injects steps: a system message the model
  # reads, and one with an empty text and user_markdown that only the user sees.
  # A notice's terminal colour codes would show as text in markdown.
  printf '%s' "$OUT" | jq -R -s -c '
    (try fromjson catch null) as $j
    | (if ($j | type) == "object" then
         [($j.hookSpecificOutput.additionalContext // ""),
          ($j.systemMessage // "" | gsub("\u001b\\[[0-9;]*m"; ""))]
       else [., ""] end) as [$model, $user]
    | [ (select($model != "") | {systemMessage: {systemMessage: $model}}),
        (select($user != "")
         | {systemMessage: {systemMessage: "", metadata: {user_markdown: $user}}}) ]
    | select(length > 0) | {injectSteps: .}'
  exit 0
fi

# One jq call, its fields NUL-separated, since a command can hold newlines. A
# shell call runs in its own `Cwd`, which can differ from the session's.
FIELDS=()
while IFS= read -r -d '' f; do FIELDS+=("$f"); done < <(printf '%s' "$INPUT" | jq -j '
  [.hookEventName, .toolCall.name, .toolCall.args.CommandLine,
   (.toolCall.args.TargetFile // .toolCall.args.AbsolutePath // .toolCall.args.Path),
   (.toolCall.args.Cwd // .cwd), .invocationNum, .transcriptPath]
  | map((. // "") | tostring + "\u0000") | add' 2>/dev/null)
[ "${#FIELDS[@]}" -eq 7 ] || deny "dnbg's $NAME hook could not read agy's hook input, so this call is blocked. Update dnbg."

case "${FIELDS[0]}" in
  PreToolUse) DNBG_HOOK_EVENT=pre-tool ;;
  PostToolUse) DNBG_HOOK_EVENT=post-tool ;;
  PreInvocation) [ "${FIELDS[5]}" = 0 ] || exit 0; DNBG_HOOK_EVENT=turn-start ;;
  Stop) DNBG_HOOK_EVENT=turn-end ;;
  *) DNBG_HOOK_EVENT= ;;
esac
# Stop carries no message, but the transcript's last step is the turn's final
# response, a finished one that calls no tool, when the turn ended on one.
# When it did not, as at a /compact or a turn cancelled mid-tool, or when agy
# writes its undocumented transcript in another shape, the check does not run:
# a turn-end with no message would say the turn asks nothing.
DNBG_HOOK_MESSAGE=
if [ "$DNBG_HOOK_EVENT" = turn-end ]; then
  DNBG_HOOK_MESSAGE=$(tail -n 1 "${FIELDS[6]}" 2>/dev/null | jq -er '
    select(.source == "MODEL" and .type == "PLANNER_RESPONSE" and .status == "DONE"
           and ((.tool_calls // []) | length) == 0)
    | .content | select(type == "string" and . != "")' 2>/dev/null) || exit 0
fi
DNBG_HOOK_CAPABILITY=
for capability in shell file-edit question notify; do
  tools=$(harness_tool "$capability") && [ -n "$tools" ] && [ -n "${FIELDS[1]}" ] || continue
  case "|$tools|" in
    *"|${FIELDS[1]}|"*) DNBG_HOOK_CAPABILITY=$capability; break ;;
  esac
done
DNBG_HOOK_COMMAND=${FIELDS[2]}
DNBG_HOOK_FILE=${FIELDS[3]}
DNBG_HOOK_CWD=${FIELDS[4]}
DNBG_HOOK_SESSION=$SESSION
DNBG_HOOK_PROMPT=
DNBG_HOOK_DISPATCHED=$DISPATCHED
DNBG_HOOK_GROUP=$(harness_hook_group)
export DNBG_HOOK_EVENT DNBG_HOOK_CAPABILITY DNBG_HOOK_COMMAND DNBG_HOOK_FILE \
  DNBG_HOOK_CWD DNBG_HOOK_SESSION DNBG_HOOK_PROMPT DNBG_HOOK_DISPATCHED \
  DNBG_HOOK_MESSAGE DNBG_HOOK_GROUP

harness_record_hook "$SESSION" "$NAME"

STATUS=0
ERRORS=$(mktemp 2>/dev/null) || ERRORS=/dev/null
REASON=$("$HOOKS/checks/$NAME.sh" 2>"$ERRORS") || STATUS=$?
DETAIL=$(tail -n 5 "$ERRORS" 2>/dev/null)
[ "$ERRORS" = /dev/null ] || rm -f "$ERRORS"
case "$STATUS:$DNBG_HOOK_EVENT" in
  0:*|*:turn-*) exit 0 ;;
  "$DNBG_DENY":*) deny "$REASON" ;;
  *) deny "dnbg's $NAME check failed (exit $STATUS), so this call is blocked rather than let through unchecked: ${DETAIL:-no output}" ;;
esac
