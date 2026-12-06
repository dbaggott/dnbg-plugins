#!/usr/bin/env bash
# PreToolUse hook: block an `AskUserQuestion` picker that no `PushNotification`
# call precedes, as the always-on rule "Notify when the operator owes an action"
# asks for just before each picker.
#
# The window a notification must fall in starts at the later of the operator's
# last prompt and the last picker this hook allowed, so one notification covers
# one picker: a picker's answer arrives as a tool result, not a prompt.
#
# Only the call is checked, never its result: by default the harness does not
# deliver a notification while the terminal is active, and that is wanted.
#
# Exit 0 = allow. Exit 2 = block; stderr is shown to the agent.

set -e

TAG='BLOCKED by dnbg-workflow:check-picker-notify'

INPUT=$(cat)
TOOL=$(echo "$INPUT" | jq -r '.tool_name // empty')

[ "$TOOL" = "AskUserQuestion" ] || exit 0

# A dispatched subagent reports to its dispatcher, which the rule exempts. Its
# call carries `agent_id`, and `transcript_path` names the main session's
# transcript (check-issue-create.sh says the same), so the path cannot tell.
AGENT_ID=$(echo "$INPUT" | jq -r '.agent_id // empty')
[ -z "$AGENT_ID" ] || exit 0

TRANSCRIPT=$(echo "$INPUT" | jq -r '.transcript_path // empty')
[ -n "$TRANSCRIPT" ] && [ -f "$TRANSCRIPT" ] || exit 0
CURRENT=$(echo "$INPUT" | jq -r '.tool_use_id // empty')

# Prints allow, block, or more when these entries hold no window start.
#
# An operator prompt is a user entry carrying text. One holding only tool
# results is not, and neither is an `isMeta` entry, which is a skill's text
# loaded by a tool call. Other injected entries, such as a task notification or
# a compaction summary, count: a later window start can only block more, at the
# cost of one re-issued picker when one lands between a notification and its
# picker.
#
# The escape: the previous tool call this turn was a picker this hook blocked,
# so a harness without `PushNotification` is blocked once per picker, not stuck.
# A blocked call's result is a tool_result whose content is the hook's stderr.
# The call being checked is excluded by id, since the transcript may hold it.
verdict() {  # <whole-file: true|false>
  jq -Rrn --arg cur "$CURRENT" --arg tag "$TAG" --argjson whole "$1" '
    [inputs | fromjson? // empty | select(.type == "user" or .type == "assistant")]
    | [ .[]
        | .isMeta as $meta | .message.content as $c
        | if .type == "assistant" then
            if ($c | type) == "array" then
              $c[] | select(.type == "tool_use") | {k: "use", id, name}
            else empty end
          elif ($c | type) == "string" then
            if $meta == true then empty else {k: "prompt"} end
          elif ($c | type) == "array" then
            (if $meta != true and any($c[]; .type == "text") then {k: "prompt"} else empty end),
            ($c[] | select(.type == "tool_result")
              | {k: "result", id: .tool_use_id, blocked: ((.content | tostring) | contains($tag))})
          else empty end ]
    | to_entries as $ev
    | ([$ev[] | select(.value.k == "result") | {key: .value.id, value: .value.blocked}]
       | from_entries) as $res
    | [$ev[] | select(.value.k == "use" and .value.id != $cur)] as $uses
    | ([$ev[] | select(.value.k == "prompt") | .key] | max // -1) as $prompt
    | ([$uses[] | select(.value.name == "AskUserQuestion" and $res[.value.id] == false) | .key]
       | max // -1) as $picker
    | ([$prompt, $picker] | max) as $start
    | ($uses | last) as $prev
    | if $prev != null and $prev.key > $prompt and $prev.value.name == "AskUserQuestion"
           and $res[$prev.value.id] == true then "allow"
      elif any($uses[]; .key > $start and .value.name == "PushNotification") then "allow"
      elif $start < 0 and ($whole | not) then "more"
      else "block" end'
}

# Read from the end: an orchestrator's transcript grows large, and the window
# start is almost always near it.
RESULT=more
for LINES in 200 2000; do
  RESULT=$(tail -n "$LINES" "$TRANSCRIPT" | verdict false)
  [ "$RESULT" = more ] || break
done
[ "$RESULT" = more ] && RESULT=$(verdict true < "$TRANSCRIPT")
[ "$RESULT" = block ] || exit 0

cat >&2 <<EOF
$TAG — no \`PushNotification\` call since the operator's last prompt or
your last picker, which the always-on rule "Notify when the operator owes an
action" asks for. Load \`PushNotification\` if it is deferred and call it, then
ask again; if this harness has no such tool, ask again and say so.
EOF
exit 2
