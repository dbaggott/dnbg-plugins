#!/usr/bin/env bash
# Turn-start, turn-end and session-start hook: dnbg's writer of the inbox
# contract (dnbg-inbox/protocol/contract.md). It writes the `inbox.ask` label
# on the agent's Herdr terminal, with what the turn asks of the operator read
# from the turn's closing line (findings-review's references/report.md, "The
# closing line").
#
# With N the label's turn when the label is valid, otherwise 0, so that the
# count goes on across restarts in the same terminal:
#
#   turn-start, one a task notification starts included: N+1, `ended` false,
#     no asks.
#   turn-end: the asks, `ended` true, at N when the label says turn N started,
#     otherwise at N+1, as for a turn whose start went unseen.
#   session-start from `startup` or `clear`: N+1, `ended` true, no asks. Any
#     other source writes nothing, since a resumed session's turn may still be
#     running.
#
# Each action under `**Your move:**` is one ask: each item of the list that
# starts beneath the line when the line ends there, otherwise the line's
# paragraph and the fenced block beneath it. A line that says only `nothing`
# or `none`, in any case, with any trailing punctuation, has no asks. An ask's
# first fenced block is its command. Its kind is `merge` when that command, or
# a code span in its text, is `gh pr merge`; `question` when its text asks a
# question or opens on a verb that asks for an answer; otherwise `check`. A
# merge ask's subject is the PR its `gh pr merge <n> --repo <owner/repo>` names,
# in its command, then its text; any other ask's, or a merge ask with no such
# command, is the first PR URL in its text.
#
# The label goes on the live Herdr terminal whose foreground process group,
# named by its leader's pid, is the one the process that ran this hook is in,
# DNBG_HOOK_GROUP, and nowhere when there is none. The terminal is not read
# from HC_TERMINAL_ID: a harness that runs every session's hooks in one shared
# server, as Codex's background daemon does, passes on the environment of the
# terminal that started the server, whatever session the hook belongs to. That
# server runs in a process group of its own, so its hooks write nothing
# (decisions 292-D2 and 292-D3).
#
# Input is the hook adapters' (adapters/claude.sh): DNBG_HOOK_EVENT, turn-start,
# turn-end or session-start; DNBG_HOOK_GROUP; at turn-end DNBG_HOOK_MESSAGE,
# the turn's final message; at session-start DNBG_HOOK_SOURCE, how the session
# started. It exits 0 whatever happens: a turn-end hook that denies keeps the
# turn going, and a turn-start one refuses the prompt.

[ "${DNBG_HOOK_DISPATCHED:-}" = 0 ] || exit 0
case "${DNBG_HOOK_GROUP:-}" in ''|0*|*[!0-9]*) exit 0 ;; esac
command -v hc >/dev/null 2>&1 && command -v jq >/dev/null 2>&1 || exit 0

# The terminal, its label's turn and whether that turn has ended, turn 0,
# ended, when the label is not valid. A label with a pid other than the
# terminal's foreground pid is another agent's, whose turn this agent cannot
# end. The write carries the foreground pid, which is that group's id. The
# terminals `hc ls` lists for each machine added to this one, as
# `<machine>/<terminal>`, have that machine's pids, so they are left out as
# the inbox core leaves them out.
TERMINAL=
while IFS= read -r address; do
  STATE=$(hc get --json -- "$address" 2>/dev/null | jq -er --argjson group "$DNBG_HOOK_GROUP" '
    select(.foreground.pid == $group)
    | (.labels["inbox.ask"] // "" | fromjson? // {})
    | if type == "object" and .version == 1 and (.writer | type) == "string" and .writer != ""
         and (.asks | type) == "array" and (.ended | type) == "boolean" and (.turn | type) == "number"
         and .turn >= 0 and .turn < 9007199254740991 and .turn == (.turn | floor)
      then "\(.turn | floor) \(.turn | floor + 1) \(.ended or .pid != $group)" else "0 1 true" end') \
    && { TERMINAL=$address; break; }
done < <(hc ls --json 2>/dev/null | jq -r '
  [.machines[]?.name | select(type == "string") | . + "/"] as $remote
  | .terminals[]?.address | select(type == "string" and . != "")
  | select(. as $a | all($remote[]; . as $p | $a | startswith($p) | not))')
[ -n "$TERMINAL" ] || exit 0
PID=$DNBG_HOOK_GROUP
read -r TURN NEXT ENDED <<<"$STATE"

label() {  # <turn> <ended> <asks>
  hc label --json -- "$TERMINAL" \
    "inbox.ask=$(jq -cn --argjson pid "$PID" --argjson turn "$1" --argjson ended "$2" --argjson asks "$3" \
      '{version: 1, writer: "dnbg", pid: $pid, turn: $turn, ended: $ended, asks: $asks}')" \
    >/dev/null 2>&1
}

case "${DNBG_HOOK_EVENT:-}" in
  turn-start) label "$NEXT" false '[]'; exit 0 ;;
  session-start)
    case "${DNBG_HOOK_SOURCE:-}" in
      startup|clear) label "$NEXT" true '[]' ;;
    esac
    exit 0 ;;
  turn-end) ;;
  *) exit 0 ;;
esac

ASKS=$(printf '%s' "${DNBG_HOOK_MESSAGE:-}" | jq -Rsc '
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
  | if $at == null or ($lines[$at].t | startswith("**Done:**")) then []
    else ($lines[$at].t | sub("^\\*\\*Your move:\\*\\*\\s*"; "")) as $head
      | if $head | test("^(nothing|none)[[:punct:]]*\\s*$"; "i") then []
        else
          # The actions follow the line itself, or start beneath it when it ends there.
          (if $head != "" then [{t: $head, f: false, d: false}] + $lines[$at + 1:]
           else $lines[$at + 1:] | .[(first(range(length) as $i | select(.[$i].t | blank | not) | $i) // length):]
           end) as $body
          | (if ($body | length) > 0 and ($body[0] | item_start($body[0].t | indent))
             then $body | items($body[0].t | indent)
             else [$body | paragraph] end)
          | map(action | select(.text != ""))
        end
    end
') || exit 0

if [ "$ENDED" = false ]; then label "$TURN" true "$ASKS"; else label "$NEXT" true "$ASKS"; fi
exit 0
