#!/usr/bin/env bats
#
# Tests for the orchestrator's check before it relays a merge handoff. `gh` is
# stubbed; the verdict is read by the real pr-verdict.sh from the stub's answer.

RELAY="${BATS_TEST_DIRNAME}/../dnbg-workflow/scripts/merge-relay.sh"
P=https://github.com/o/r/pull/5
Q=https://github.com/o/s/pull/6
A=https://github.com/o/r/issues/1
B=https://github.com/o/s/issues/2
PHRASE='pending (deferred until after the first clean round)'

setup() {
  STUB="$BATS_TEST_TMPDIR/bin"; mkdir -p "$STUB"
  export D="$BATS_TEST_TMPDIR/data"; mkdir -p "$D"
  # A missing data file makes the read fail, as a failed request does.
  cat > "$STUB/gh" <<'SH'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") case "$*" in *headRefOid*) cat "$D/verdict-$3" ;; *) cat "$D/body-$3" ;; esac ;;
  "api --paginate") n="${3%/comments}"; cat "$D/comments-${n##*/}" ;;
  *) echo "unexpected gh $*" >&2; exit 1 ;;
esac
SH
  chmod +x "$STUB/gh"
  export PATH="$STUB:$PATH"
  pr 5; pr 6; body 5 "Done."; body 6 "Done."
  echo '[]' > "$D/comments-1"; echo '[]' > "$D/comments-2"
}

# <n> [state] [reviewed sha] [reviewed at]
pr() {
  jq -n --arg s "${2:-APPROVED}" --arg c "${3:-aaa}" --arg t "${4-2026-01-02T00:00:00Z}" '
    {headRefOid: "aaa", reviewDecision: "",
     commits: [{oid: "aaa", committedDate: "2026-01-01T00:00:00Z"}],
     reviews: [{state: $s, submittedAt: $t, commit: {oid: $c}}]}' > "$D/verdict-$1"
}
body() { jq -n --arg b "$2" '{body: $b}' > "$D/body-$1"; }
# <issue> <basis>...: one decided row per basis, its comment numbered from 1.
rows() {
  local n="$1"; shift
  jq -n --arg n "$n" '[$ARGS.positional | to_entries[]
    | {html_url: "row-\($n)-\(.key + 1)",
       body: "Decision log: \($n)-D\(.key + 1) — decided\n\n**Question:** q\n**Answer:** a\(.key + 1)\n**Basis:** \(.value)"}]' \
    --args "$@" > "$D/comments-$n"
}
last() { printf '%s' "${lines[${#lines[@]}-1]}"; }

@test "an approved PR relays, with its verdict_sha" {
  run "$RELAY" --pr=$P --issue=$A
  [ "$status" -eq 0 ]
  [ "$output" = "pr $P ok=1 verdict=APPROVED verdict_sha=aaa at_head=1 reviewed_after_head=1
result=OK next=RELAY" ]
}

@test "each field alone sends the PR back" {
  pr 5 CHANGES_REQUESTED
  run "$RELAY" --pr=$P --issue=$A
  [ "${lines[0]}" = "pr $P ok=0 verdict=CHANGES_REQUESTED verdict_sha=aaa at_head=1 reviewed_after_head=1" ]
  [ "$(last)" = "result=OK next=SEND_BACK" ]
  pr 5 APPROVED bbb
  run "$RELAY" --pr=$P --issue=$A
  [ "${lines[0]}" = "pr $P ok=0 verdict=APPROVED verdict_sha=bbb at_head=0 reviewed_after_head=1" ]
  [ "$(last)" = "result=OK next=SEND_BACK" ]
  pr 5 APPROVED aaa 2025-12-31T00:00:00Z
  run "$RELAY" --pr=$P --issue=$A
  [ "${lines[0]}" = "pr $P ok=0 verdict=APPROVED verdict_sha=aaa at_head=1 reviewed_after_head=0" ]
  [ "$(last)" = "result=OK next=SEND_BACK" ]
  pr 5 APPROVED aaa ""
  run "$RELAY" --pr=$P --issue=$A
  [[ "${lines[0]}" == "pr $P ok=0 "*" reviewed_after_head=unknown" ]]
  [ "$(last)" = "result=OK next=SEND_BACK" ]
}

@test "a deferred run sends an approved PR back, printing the line, wrapped or not" {
  body 5 "Intro.
- [ ] The live run: \`$PHRASE\`, since it overlaps.
More."
  run "$RELAY" --pr=$P --issue=$A
  [[ "${lines[0]}" == "pr $P ok=1 "* ]]
  [ "${lines[1]}" = "deferred $P - [ ] The live run: \`$PHRASE\`, since it overlaps." ]
  [ "$(last)" = "result=OK next=SEND_BACK" ]
  body 5 $'- The run: pending (deferred until\n  after the first clean round).'
  run "$RELAY" --pr=$P --issue=$A
  [ "${lines[1]}" = "deferred $P - The run: $PHRASE." ]
  [ "$(last)" = "result=OK next=SEND_BACK" ]
  body 5 $'> - The run: Pending (deferred until\r\n> after the first clean round).'
  run "$RELAY" --pr=$P --issue=$A
  [ "${lines[1]}" = "deferred $P > - The run: P${PHRASE#p}." ]
  [ "$(last)" = "result=OK next=SEND_BACK" ]
}

@test "siblings relay together, and one that fails sends the set back by name" {
  run "$RELAY" --pr=$P --pr=$Q --issue=$A
  [ "$(last)" = "result=OK next=RELAY" ]
  pr 5 DISMISSED
  run "$RELAY" --pr=$P --pr=$Q --issue=$A
  [[ "${lines[0]}" == "pr $P ok=0 "* && "${lines[1]}" == "pr $Q ok=1 "* ]]
  [ "$(last)" = "result=OK next=SEND_BACK" ]
}

@test "decided rows are listed by how their Basis opens, on every issue" {
  rows 1 'allowlist (g). Forced.' 'allowlist (h): new input' 'allowlist (i)' \
    'allowlist (a). x' 'allowlist (b)' 'allowlist (c), not (h)' 'allowlist (d)' 'allowlist (e)' 'allowlist (f)' \
    'operator, in session; not (g)' 'Departs; not forced under (g)' 'allowlist (z)' ''
  rows 2 'allowlist (h)'
  run "$RELAY" --pr=$P --issue=$A --issue=$B
  [ "$(grep '^row ' <<<"$output")" = "row row-1-1 basis=g Decision log: 1-D1 — decided · **Answer:** a1
row row-1-2 basis=h Decision log: 1-D2 — decided · **Answer:** a2
row row-1-3 basis=i Decision log: 1-D3 — decided · **Answer:** a3
row row-1-11 basis=unclassified Decision log: 1-D11 — decided · **Answer:** a11
row row-1-12 basis=unclassified Decision log: 1-D12 — decided · **Answer:** a12
row row-1-13 basis=unclassified Decision log: 1-D13 — decided · **Answer:** a13
row row-2-1 basis=h Decision log: 2-D1 — decided · **Answer:** a1" ]
  [ "$(last)" = "result=OK next=RELAY" ]
}

@test "rows are listed with SEND_BACK too, and from every page" {
  pr 5 CHANGES_REQUESTED
  rows 1 'allowlist (g)'
  cat "$D/comments-1" "$D/comments-1" > "$D/two"; mv "$D/two" "$D/comments-1"
  run "$RELAY" --pr=$P --issue=$A
  [ "$(grep -c '^row row-1-1 basis=g' <<<"$output")" -eq 2 ]
  [ "$(last)" = "result=OK next=SEND_BACK" ]
}

@test "a proposed or applied row, and a comment that is no row, are not listed" {
  jq -n '[{html_url: "u", body: "Decision log: D1 — proposed\n\n**Basis:** allowlist (g)"},
          {html_url: "u", body: "Decision log: D1 — applied\n\n**Basis:** allowlist (h)"},
          {html_url: "u", body: "Not a row\n\n**Basis:** allowlist (h)"},
          {html_url: "u", body: ""}]' > "$D/comments-1"
  run "$RELAY" --pr=$P --issue=$A
  [ "${#lines[@]}" -eq 2 ]
}

@test "a failed or unreadable read is an error alone, with no next=" {
  local f
  for f in verdict-5:verdict-pr-view body-5:description comments-1:comments; do
    mv "$D/${f%%:*}" "$D/kept"
    run "$RELAY" --pr=$P --issue=$A
    [ "$status" -eq 0 ]
    [[ "$output" == "result=ERROR reason=${f#*:} url=https://"* && "$output" != *next=* ]] || { echo "$f: $output"; false; }
    echo '{"message":"Not Found"}' > "$D/${f%%:*}"
    run "$RELAY" --pr=$P --issue=$A
    [[ "$output" == "result=ERROR reason=${f#*:}"* && "$output" != *next=* ]] || { echo "$f shape: $output"; false; }
    mv "$D/kept" "$D/${f%%:*}"
  done
  : > "$D/comments-1"
  run "$RELAY" --pr=$P --issue=$A
  [ "$output" = "result=ERROR reason=comments url=$A" ]
}

@test "a call without a PR or an issue, or with a malformed one, is refused" {
  local args
  for args in "--pr=$P" "--issue=$A" "--pr=$A --issue=$A" "--pr=$P --issue=$P" "--pr=$P --issue=$A x"; do
    # shellcheck disable=SC2086  # Each case is a list of arguments.
    run "$RELAY" $args
    [ "$output" = "result=ERROR reason=bad-args" ] || { echo "$args: $output"; false; }
  done
}
