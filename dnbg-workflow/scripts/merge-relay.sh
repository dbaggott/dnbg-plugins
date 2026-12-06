#!/usr/bin/env bash
# Whether the orchestrator relays a merge handoff to the operator, and which
# decisions it made alone go with it.
#
#   merge-relay.sh --pr=<PR URL>… --issue=<issue URL>…
#
# Several `--pr` are siblings relayed together. `--issue` is each issue they
# resolve, passed in because a sibling may carry no closing keyword.
#
# Prints the lines below, then exactly one result line, then exits 0:
#   pr <PR URL> ok=0|1 verdict=<state> verdict_sha=<sha> at_head=0|1 reviewed_after_head=0|1|unknown
#   deferred <PR URL> <description line>
#   row <comment URL> basis=g|h|i|unclassified <first line> · <**Answer:** line>
#   result=OK next=RELAY|SEND_BACK
#   result=ERROR reason=bad-args|unsupported-forge|verdict-<pr-verdict.sh reason>|description|comments [url=<URL>]
#
# `next=RELAY` needs every PR at `ok=1`, the one combination of fields that
# `pr-verdict.sh` says means HEAD is approved, and no `deferred` line. One is
# printed per place a description records a run as `pending (deferred until
# after the first clean round)`, wrapped or not, in a blockquote too, so a caller
# can tell a record from a description that only quotes the phrase. A failed
# read prints its ERROR line alone.
#
# A `row` is printed, with either `next=`, per `Decision log: <ID> — decided`
# comment on the issues, by how its **Basis** opens: `allowlist (g)`, `(h)` or
# `(i)` is listed, `allowlist (a)` to `(f)` and `operator` are not, and anything
# else, a missing **Basis** included, is listed as `unclassified`. Text after
# the opening is not read. The **Answer** line is cut at 160 characters.
#
# ⚠️ THE FORGE IS ASSUMED TO BE GITHUB: the `FORGE` guard
# below refuses any other forge. The output above is not GitHub-shaped.
set -euo pipefail
unset GH_TOKEN

HERE="$(cd "$(dirname "$0")" && pwd)"
fail() { echo "result=ERROR reason=$1${2:+ url=$2}"; exit 0; }

PRS=(); ISSUES=()
for arg in "$@"; do
  VAL="${arg#*=}"
  case "$arg" in
    --pr=*)
      [[ "$VAL" =~ ^https://github\.com/[^/]+/[^/]+/pull/[1-9][0-9]*$ ]] || fail bad-args
      PRS+=("$VAL") ;;
    --issue=*)
      [[ "$VAL" =~ ^https://github\.com/[^/]+/[^/]+/issues/[1-9][0-9]*$ ]] || fail bad-args
      ISSUES+=("$VAL") ;;
    *) fail bad-args ;;
  esac
done
[ "${#PRS[@]}" -gt 0 ] && [ "${#ISSUES[@]}" -gt 0 ] || fail bad-args

FORGE="${FORGE:-github}"
[ "$FORGE" = github ] || fail unsupported-forge

# <URL> -> sets REPO and N
parse() { local p="${1#https://github.com/}"; N="${p##*/}"; REPO="${p%/*/*}"; }
field() { local v="${VERDICT#* "$1"=}"; printf '%s' "${v%% *}"; }

OUT=""; NL=$'\n'; NEXT=RELAY
for url in "${PRS[@]}"; do
  parse "$url"
  VERDICT=$("$HERE/pr-verdict.sh" "$REPO" "$N") || fail verdict-unknown "$url"
  case "$VERDICT" in
    "result=OK "*) ;;
    "result=ERROR reason="*) fail "verdict-${VERDICT#result=ERROR reason=}" "$url" ;;
    *) fail verdict-unknown "$url" ;;
  esac
  OK=0
  if [ "$(field verdict)" = APPROVED ] && [ "$(field at_head)" = 1 ] \
     && [ "$(field reviewed_after_head)" = 1 ]; then OK=1; else NEXT=SEND_BACK; fi
  OUT+="pr $url ok=$OK verdict=$(field verdict) verdict_sha=$(field verdict_sha)"
  OUT+=" at_head=$(field at_head) reviewed_after_head=$(field reviewed_after_head)$NL"

  BODY=$(gh pr view "$N" --repo "$REPO" --json body 2>/dev/null) || fail description "$url"
  DEFERRED=$(printf '%s' "$BODY" | jq -rn --arg url "$url" '
    input | if (.body | type) == "string" then .body else error("no body") end
    | ("pending (deferred until after the first clean round)"
       | gsub("(?<p>[()])"; "\\\(.p)") | gsub(" "; "[\\s>]+")) as $phrase
    | scan("(?i)[^\n]*\($phrase)[^\n]*")
    | "deferred \($url) \(gsub("\\s*\n[\\s>]*"; " "))"' 2>/dev/null) || fail description "$url"
  [ -z "$DEFERRED" ] || { NEXT=SEND_BACK; OUT+="$DEFERRED$NL"; }
done

for url in "${ISSUES[@]}"; do
  parse "$url"
  COMMENTS=$(gh api --paginate "repos/$REPO/issues/$N/comments" 2>/dev/null) || fail comments "$url"
  # `input` first, so an empty answer is an error rather than no rows.
  ROWS=$(printf '%s' "$COMMENTS" | jq -rn '
    (input, inputs) | if type == "array" then .[] else error("not a list") end
    | (.body // "" | split("\n") | map(rtrimstr("\r"))) as $lines
    | select($lines[0] // "" | test("^Decision log: .* — decided\\s*$"))
    | def line($label): [ $lines[] | select(startswith($label)) ] | first // "";
      (line("**Basis:**") | ltrimstr("**Basis:**") | sub("^\\s+"; "")) as $basis
    | (if $basis | test("^(operator|allowlist \\([a-f]\\))") then empty
       elif $basis | test("^allowlist \\([ghi]\\)") then $basis[11:12]
       else "unclassified" end) as $k
    | "row \(.html_url) basis=\($k) \($lines[0]) · \(line("**Answer:**")[:160])"
  ' 2>/dev/null) || fail comments "$url"
  [ -z "$ROWS" ] || OUT+="$ROWS$NL"
done

printf '%sresult=OK next=%s\n' "$OUT" "$NEXT"
