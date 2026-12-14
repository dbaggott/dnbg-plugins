#!/usr/bin/env bash
# Turn-end and turn-start hook: writes what the turn asks of the operator to the
# agent's Herdr terminal, as the `inbox.ask` label
# (dnbg-inbox/protocol/ask-label.schema.json), read from the turn's closing line
# (findings-review's references/report.md, "The closing line").
#
# The label counts turns itself, rather than leaving that to Herdr: Claude Code
# goes on reporting `working` after a turn ends while a background task or agent
# it started runs, and Herdr's turn moves only when that status leaves
# `working`, so neither says the turn has ended. At every turn end of a main
# session the hook writes the asks, an empty list when nothing is owed, with
# `ended` true and a turn one past the label's last. At every turn start,
# including one a task notification starts, it writes the same turn with `ended`
# false and no asks, so the inbox stops showing the turn that was.
#
# Each action under `**Your move:**` is one ask: each item of the list that
# starts beneath the line when the line ends there, otherwise the line's
# paragraph and the fenced block beneath it. Its first fenced block is its
# command. Its kind is `merge` when that command, or
# a code span in its text, is `gh pr merge`; `question` when its text asks a
# question or opens on a verb that asks for an answer; otherwise `check`. A
# merge ask's subject is the PR its `gh pr merge <n> --repo <owner/repo>` names,
# in its command, then its text; any other ask's, or a merge ask with no such
# command, is the first PR URL in its text.
#
# Input is the hook adapters' (adapters/claude.sh): DNBG_HOOK_EVENT, turn-end or
# turn-start, and at turn-end DNBG_HOOK_MESSAGE carrying the turn's final
# message. It exits 0 whatever happens: a turn-end hook that denies keeps the
# turn going, and a turn-start one refuses the prompt.

[ -n "${HC_TERMINAL_ID:-}" ] && [ "${DNBG_HOOK_DISPATCHED:-}" = 0 ] || exit 0
command -v hc >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || exit 0

# The label's last turn, 0 when no label counting turns is there.
TURN=$(hc get --json -- "$HC_TERMINAL_ID" 2>/dev/null | jq -e '
  (.labels["inbox.ask"] // "" | fromjson? // {})
  | if type == "object" and (.ended | type) == "boolean" and (.turn | type) == "number" and .turn >= 0 and .turn == (.turn | floor)
    then .turn else 0 end') || exit 0

case "${DNBG_HOOK_EVENT:-}" in
  turn-start)
    hc label --json -- "$HC_TERMINAL_ID" \
      "inbox.ask=$(jq -cn --argjson turn "$TURN" '{version: 1, writer: "dnbg", turn: $turn, ended: false, asks: []}')" \
      >/dev/null 2>&1
    exit 0 ;;
  turn-end) ;;
  *) exit 0 ;;
esac

LABEL=$(printf '%s' "${DNBG_HOOK_MESSAGE:-}" | jq -Rsc --argjson turn "$TURN" '
  def strip: sub("^\\s+"; "") | sub("\\s+$"; "");
  def blank: test("^\\s*$");
  def indent: capture("^(?<i>[ \t]*)").i | length;
  def marker: "([-*+]|[0-9]+[.)])\\s";
  # Each line, with `f` when it belongs to a fenced block and `d` when it is a
  # fence delimiter. A fence closes only on the delimiter that opened it.
  def classify:
    reduce .[] as $l ({open: null, out: []};
      ([$l | capture("^[ \t]*(?<d>```|~~~)").d] | first) as $d
      | if .open == null and $d then .out += [{t: $l, f: true, d: true}] | .open = $d
        elif .open != null and $d == .open then .out += [{t: $l, f: true, d: true}] | .open = null
        else .out += [{t: $l, f: (.open != null), d: false}] end)
    | .out;
  def item_start($base): (.f | not) and (.t | indent) == $base and (.t | test("^\\s*" + marker));
  # The lines of each list item at indent $base, up to the first line outside the list.
  def items($base):
    reduce .[] as $l ({items: [], done: false};
      if .done then .
      elif ($l | item_start($base)) then .items += [[$l]]
      elif ($l.f | not) and ($l.t | blank | not) and ($l.t | indent) <= $base then .done = true
      else .items[(.items | length) - 1] += [$l] end)
    | .items;
  # One action written as a paragraph: the paragraph, and the fenced block
  # beneath it if one follows.
  def paragraph:
    (first(range(length) as $i | select(.[$i].f or (.[$i].t | blank)) | $i) // length) as $p
    | (first(range($p; length) as $i | select(.[$i].t | blank | not) | $i) // length) as $q
    | if $q < length and .[$q].d
      then (first(range($q + 1; length) as $i | select(.[$i].d) | $i) // (length - 1)) as $e
        | .[:$p] + .[$q:$e + 1]
      else .[:$p] end;
  def command:
    [range(length) as $i | select(.[$i].d) | $i] as $d
    | if ($d | length) == 0 then null
      else (.[$d[0]].t | indent) as $n
        | [.[$d[0] + 1:($d[1] // length)][].t | .[([$n, indent] | min):]] | join("\n")
      end;
  def action:
    (.[0].t |= sub("^\\s*" + marker + "\\s*"; "")) as $lines
    | ([$lines[] | select(.f | not) | .t | sub("\\s+$"; "")] | join("\n")
       | gsub("\n{3,}"; "\n\n") | strip) as $prose
    | ($lines | command) as $command
    | (if $prose == "" then ($command // "") else $prose end) as $text
    | (if (($command // "") | test("(^|\\s)gh pr merge(\\s|$)"))
          or ($text | test("`gh pr merge[\\s`]")) then "merge"
       elif ($text | test("\\?($|[\\s)*_`\"])"))
          or ($text | test("^[*_]*(answer|approve|confirm|choose|decide|pick|reply|say|sign off|tell me)\\b"; "i"))
       then "question"
       else "check" end) as $kind
    | ([(if $kind == "merge" then ($command // ""), $text else empty end)
        | capture("(^|[\\s`])gh pr merge (?<n>[1-9][0-9]*) --repo (?<r>[A-Za-z0-9_-]+/[A-Za-z0-9._-]+)([\\s`]|$)")
        | "https://github.com/\(.r)/pull/\(.n)"]
       + [$text | match("https?://[^\\s/]+/[^\\s/]+/[^\\s/]+/pull/[0-9]+"; "g").string]
       | first) as $subject
    | {kind: $kind, text: $text}
      + (if $subject then {subject: $subject} else {} end)
      + (if $command then {command: $command} else {} end);
  (split("\n") | classify) as $lines
  | ([range($lines | length) as $i
      | select(($lines[$i].f | not) and ($lines[$i].t | test("^\\*\\*(Your move|Done):\\*\\*")))
      | $i] | last) as $at
  | {version: 1, writer: "dnbg", turn: ($turn + 1), ended: true,
     asks: (if $at == null or ($lines[$at].t | startswith("**Done:**")) then []
            else ($lines[$at].t | sub("^\\*\\*Your move:\\*\\*\\s*"; "")) as $head
              # The actions follow the line itself, or start beneath it when it ends there.
              | (if $head != "" then [{t: $head, f: false, d: false}] + $lines[$at + 1:]
                 else $lines[$at + 1:] | .[(first(range(length) as $i | select(.[$i].t | blank | not) | $i) // length):]
                 end) as $body
              | (if ($body | length) > 0 and ($body[0] | item_start($body[0].t | indent))
                 then $body | items($body[0].t | indent)
                 else [$body | paragraph] end)
              | map(action | select(.text != ""))
            end)}
') || exit 0

hc label --json -- "$HC_TERMINAL_ID" "inbox.ask=$LABEL" >/dev/null 2>&1
exit 0
