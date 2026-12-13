#!/usr/bin/env bash
# Turn-end hook: writes what the turn asks of the operator to the agent's Herdr
# terminal, as the `inbox.ask` label (dnbg-inbox/protocol/ask-label.schema.json),
# read from the turn's closing line (findings-review's references/report.md,
# "The closing line"). It writes at every turn end of a main session, an empty
# list when nothing is owed, since the inbox ignores a label from an earlier
# turn.
#
# Each action under `**Your move:**` is one ask: each top-level list item when
# the line is followed by a list, otherwise the line and what follows it. Its
# first fenced block is its command. Its kind is `merge` when that command, or
# a code span in its text, is `gh pr merge`; `question` when its text asks a
# question or opens on a verb that asks for an answer; otherwise `check`. The
# first PR URL in its text is its subject.
#
# Input is the hook adapters' (adapters/claude.sh), DNBG_HOOK_MESSAGE carrying
# the turn's final message. It exits 0 whatever happens: a turn-end hook that
# denies keeps the turn going.

[ -n "${HC_TERMINAL_ID:-}" ] && [ "${DNBG_HOOK_DISPATCHED:-}" = 0 ] || exit 0
command -v hc >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || exit 0

# Herdr advances the terminal's turn when the agent goes done, after this hook
# has run, so the label is for the turn after the one read here (observed on
# hc 0.1.23).
TURN=$(hc get --json -- "$HC_TERMINAL_ID" 2>/dev/null | jq -e '.turn | numbers + 1') || exit 0

LABEL=$(printf '%s' "${DNBG_HOOK_MESSAGE:-}" | jq -Rsc --argjson turn "$TURN" '
  def strip: sub("^\\s+"; "") | sub("\\s+$"; "");
  def indent: capture("^(?<i>[ \t]*)").i | length;
  def is_fence: test("^[ \t]*```");
  # Each line, and whether it belongs to a fenced block, delimiters included.
  def classify:
    reduce .[] as $l ({in: false, out: []};
      if ($l | is_fence) then .out += [{t: $l, f: true}] | .in = (.in | not)
      else .out += [{t: $l, f: .in}] end)
    | .out;
  def item_start: (.f | not) and (.t | test("^([-*]|[0-9]+\\.)\\s"));
  def ends_list: (.f | not) and (.t | test("^\\S")) and (item_start | not);
  # The lines of each top-level list item, up to the first line outside it.
  def items:
    reduce .[] as $l ({items: [], done: false};
      if .done then .
      elif ($l | item_start) then .items += [[$l]]
      elif (.items | length) == 0 then .
      elif ($l | ends_list) then .done = true
      else .items[(.items | length) - 1] += [$l] end)
    | .items;
  def command:
    [range(length) as $i | select(.[$i].f and (.[$i].t | is_fence)) | $i] as $d
    | if ($d | length) == 0 then null
      else (.[$d[0]].t | indent) as $n
        | [.[$d[0] + 1:($d[1] // length)][].t | .[([$n, indent] | min):]] | join("\n")
      end;
  def action:
    (.[0].t |= sub("^([-*]|[0-9]+\\.)\\s+"; "")) as $lines
    | ([$lines[] | select(.f | not) | .t | sub("\\s+$"; "")] | join("\n")
       | gsub("\n{3,}"; "\n\n") | strip) as $prose
    | ($lines | command) as $command
    | (if $prose == "" then ($command // "") else $prose end) as $text
    | ([$text | match("https?://[^\\s/]+/[^\\s/]+/[^\\s/]+/pull/[0-9]+"; "g").string] | first) as $subject
    | {kind: (if (($command // "") | test("(^|\\s)gh pr merge(\\s|$)"))
                  or ($text | test("`gh pr merge\\s")) then "merge"
              elif ($text | test("\\?($|[\\s)*_`\"])"))
                  or ($text | test("^[*_]*(answer|approve|confirm|choose|decide|pick|reply|say|sign off|tell me)\\b"; "i"))
              then "question"
              else "check" end),
       text: $text}
      + (if $subject then {subject: $subject} else {} end)
      + (if $command then {command: $command} else {} end);
  (split("\n") | classify) as $lines
  | ([range($lines | length) as $i
      | select(($lines[$i].f | not) and ($lines[$i].t | test("^\\*\\*(Your move|Done):\\*\\*")))
      | $i] | last) as $at
  | {version: 1, writer: "dnbg", turn: $turn,
     asks: (if $at == null or ($lines[$at].t | startswith("**Done:**")) then []
            else $lines[$at + 1:] as $rest
              | (if any($rest[]; item_start) then $rest | items
                 else [[{t: ($lines[$at].t | sub("^\\*\\*Your move:\\*\\*\\s*"; "")), f: false}] + $rest]
                 end)
              | map(action | select(.text != ""))
            end)}
') || exit 0

hc label --json -- "$HC_TERMINAL_ID" "inbox.ask=$LABEL" >/dev/null 2>&1
exit 0
