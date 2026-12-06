#!/usr/bin/env bats
#
# Tests for who starts a PR's reviewer. The reviewer's state is the real
# resolver's answer over a role configuration of the test's own; `gh` is stubbed
# for the assignment read.

START="${BATS_TEST_DIRNAME}/../dnbg-workflow/scripts/reviewer-start.sh"
A=https://github.com/acme/a/pull/1
B=https://github.com/acme/b/pull/2
ASSIGNED="Claude Code is acting as reviewer on this issue."

setup() {
  local v; for v in $(compgen -v DNBG_); do unset "$v"; done
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"
  export COMMENTS="$BATS_TEST_TMPDIR/comments" CLOSES="$BATS_TEST_TMPDIR/closes"
  echo '[]' > "$COMMENTS"; echo https://github.com/acme/a/issues/7 > "$CLOSES"
  STUB="$BATS_TEST_TMPDIR/bin"; mkdir -p "$STUB"
  cat > "$STUB/gh" <<'EOF'
#!/usr/bin/env bash
case "$*" in
  "pr view https://github.com/acme/a/pull/1 "*) cat "$CLOSES" ;;
  "pr view "*) ;;
  *"repos/acme/a/issues/7/comments"*) cat "$COMMENTS" ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$STUB/gh"; export PATH="$STUB:$PATH"
}

state() {  # <ready|not-configured|error>
  unset DNBG_REVIEWER_APP_ID DNBG_REVIEWER_SLUG
  case "$1" in
    ready) export DNBG_REVIEWER_APP_ID=42 DNBG_REVIEWER_SLUG=rev-bot ;;
    error) export DNBG_REVIEWER_APP_ID=42 ;;   # no slug: the resolver's no-login
  esac
}
comment() {  # <id> <login> <body>
  jq -nc --arg i "$1" --arg l "$2" --arg b "$3" \
    '{user: {login: $l}, body: $b, html_url: "https://github.com/acme/a/issues/7#issuecomment-\($i)"}'
}
assigned_is() { run "$START" --pr=$B --pr=$A; [ "$output" = "result=OK reviewer=ready assigned=$1" ] || { echo "$output"; false; }; }

@test "the read before the picker says each reviewer state" {
  local s
  for s in ready not-configured error; do
    state "$s"; run "$START" --pr=$A
    [ "$status" -eq 0 ]
    [ "$output" = "result=OK reviewer=$s assigned=none" ] || { echo "$output"; false; }
  done
}

@test "the latest assignment comment the reviewer bot posted on the closed issue is named" {
  state ready
  # Two pages, as --paginate prints them.
  { jq -sc . <(comment 1 'rev-bot[bot]' "$ASSIGNED"); jq -sc . <(comment 2 'rev-bot[bot]' "$ASSIGNED"; comment 3 'rev-bot[bot]' "Other."); } > "$COMMENTS"
  assigned_is 'https://github.com/acme/a/issues/7#issuecomment-2'
}

@test "someone else's copy of the assignment comment, or a PR closing no issue, is none" {
  state ready
  jq -sc . <(comment 1 someone "$ASSIGNED"; comment 2 'rev-bot[bot]' "Quoting: $ASSIGNED") > "$COMMENTS"
  assigned_is none
  jq -sc . <(comment 1 'rev-bot[bot]' "$ASSIGNED") > "$COMMENTS"; : > "$CLOSES"
  assigned_is none
}

@test "an assignment read that fails is unknown" {
  state ready; rm "$COMMENTS"
  assigned_is unknown
  echo '[]' > "$COMMENTS"; rm "$CLOSES"
  assigned_is unknown
}

# Every combination of state, who starts, handoff, and one PR or siblings.
@test "each combination spawns only for a ready reviewer the agent starts and keeps, and its line fits" {
  local s who hand n args line first want block suffix
  for s in ready not-configured error; do for who in agent operator; do
  for hand in '' --handoff; do for n in 1 2; do
    state "$s"; args=(--pr=$A); [ "$n" = 1 ] || args+=(--pr=$B)
    run "$START" "${args[@]}" --starts=$who $hand
    echo "== $s $who $hand $n"; echo "$output"
    [ "$status" -eq 0 ]
    first="${lines[0]}" line="${lines[1]}" want=no
    [ "$s$who$hand" != readyagent ] || want=yes
    [ "$first" = "result=OK reviewer=$s spawn=$want" ]

    if [ "$want" = yes ]; then
      [[ "$line" == "**Done:** "*"running"*"watching"*"$A"*"Leave this session open: the reviewer"*" with it." ]]
      [ "$n" = 1 ] || [[ "$line" == *"$B"* ]]
    else
      [[ "$line" == "**Your move:** "* ]]
      if [ "$s$who" = readyagent ]; then
        [[ "$line" != *'`review '* && "$line" == *"fresh session starts the reviewer"* ]]
      else
        [[ "$line" == *"\`review $A\`"* ]]
        [ "$n" = 1 ] || [[ "$line" == *"\`review $A\`, \`review $B\`"* ]]
      fi
    fi
    case "$s" in
      not-configured) [[ "$line" == *'set one up first with `reviewer-setup`. Then start'* ]] ;;
      error) [[ "$line" == *"until this is fixed: reason=no-login: "*"DNBG_REVIEWER_SLUG. Then start"* ]] ;;
      ready) [[ "$line" != *reviewer-setup* ]] ;;
    esac

    block=$(sed -n '/^```$/,/^```$/p' <<<"$output" | grep -v '^```$' || true)
    suffix=""; [ "$s$who" != readyagent ] || suffix=" and start its reviewer"
    if [ -n "$hand" ]; then
      [[ "$line" == *'`/clear`'* && "$line" != *"Leave this session open"* ]]
      want="take $A to merge$suffix"; [ "$n" = 1 ] || want+=$'\n'"take $B to merge$suffix"
      [ "$block" = "$want" ]
    else
      [ -z "$block" ]
      [[ "$line" == *"Leave this session open"* && "$line" != *'/clear'* ]]
    fi
  done; done; done; done
}

@test "a missing PR, a URL that is no PR, a bad --starts and a lone --handoff are refused" {
  local args
  for args in "" "--pr=https://github.com/acme/a/issues/1" "--pr=$A --starts=me" "--pr=$A --handoff" "--pr=$A x"; do
    # shellcheck disable=SC2086  # Each case is a list of arguments.
    run "$START" $args
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "result=ERROR reason=bad-args" ] || { echo "$args: $output"; false; }
  done
}
