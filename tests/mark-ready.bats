#!/usr/bin/env bats
#
# Tests for the mark-ready step. `gh` is stubbed: the PR's draft state is a
# file that `gh pr ready` flips, and each read can be made to fail. `date` is
# stubbed to record its place among the calls. No role is configured, so the
# author falls back to the operator.

bats_require_minimum_version 1.5.0

MARK="${BATS_TEST_DIRNAME}/../dnbg-workflow/scripts/mark-ready.sh"
SHA=1111111111111111111111111111111111111111
COMMITTED=2026-08-01T00:00:00Z
NOW=2026-08-02T00:00:00Z

load trace-dir
load reap

setup() {
  contain_traces
  local v
  for v in $(compgen -v DNBG_); do unset "$v"; done
  unset GH_TOKEN GITHUB_TOKEN
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"; mkdir -p "$XDG_CONFIG_HOME"
  SCRIPTS=$(cd "$(dirname "$MARK")" && pwd)
  STUB="$BATS_TEST_TMPDIR/bin"; mkdir -p "$STUB"
  export CALLS="$BATS_TEST_TMPDIR/calls"; : > "$CALLS"
  export DRAFT_FILE="$BATS_TEST_TMPDIR/draft"; echo true > "$DRAFT_FILE"
  export FAIL="$BATS_TEST_TMPDIR/fail"; : > "$FAIL"   # draft, ready or head
  export SHA COMMITTED NOW
  cat > "$STUB/gh" <<'STUB_EOF'
#!/usr/bin/env bash
jq_of() {  # <json> <args…> — applies the --jq in the args
  local json=$1 prev="" expr="."; shift
  for a in "$@"; do [ "$prev" != --jq ] || expr=$a; prev=$a; done
  printf '%s' "$json" | jq -r "$expr"
}
case "$*" in
  "api user"*) echo operator ;;
  "pr view 7 --repo o/r --json isDraft "*)
    ! grep -qx draft "$FAIL" || exit 1
    jq_of "{\"isDraft\": $(cat "$DRAFT_FILE")}" "$@" ;;
  "pr ready 7 --repo o/r")
    echo ready >> "$CALLS"
    if grep -qx ready "$FAIL"; then echo "GraphQL: no permission" >&2; exit 1; fi
    echo false > "$DRAFT_FILE"; echo "marked as ready" ;;
  "pr view 7 --repo o/r --json headRefOid,commits "*)
    ! grep -qx head "$FAIL" || exit 1
    jq_of "{\"headRefOid\": \"$SHA\", \"commits\": [{\"committedDate\": \"2026-07-01T00:00:00Z\"}, {\"committedDate\": \"$COMMITTED\"}]}" "$@" ;;
  *) exit 1 ;;
esac
STUB_EOF
  printf '#!/usr/bin/env bash\necho date >> "$CALLS"\necho "$NOW"\n' > "$STUB/date"
  chmod +x "$STUB/gh" "$STUB/date"
  export PATH="$STUB:$PATH"
}

mark() { run --separate-stderr "$MARK" o/r 7 --round-dir="/d/it's" "$@"; }

arm() {  # <since> -> the watch call expected
  printf '"%s/watch-pr.sh" o/r 7 %s %s "" --role=author --round-dir=%s --last-verdict=' \
    "$SCRIPTS" "$SHA" "$1" "'/d/it'\\''s'"
}

@test "a draft is marked ready, and since is the clock read before that" {
  mark
  [ "$status" -eq 0 ]
  [ "$output" = "$(printf '%s\n' "── arm ──" "$(arm "$NOW")" "result=OK head=$SHA was_draft=1")" ]
  [ "$(cat "$CALLS")" = $'date\nready' ]
  [[ $stderr == *"as-role.sh: result=OK as=operator"* ]]
}

@test "a PR already ready is not marked again, and since is its last commit's date" {
  echo false > "$DRAFT_FILE"
  mark
  [ "$output" = "$(printf '%s\n' "── arm ──" "$(arm "$COMMITTED")" "result=OK head=$SHA was_draft=0")" ]
  ! grep -q ready "$CALLS" || false
}

@test "a failed ready call prints no line, and its error reaches stderr" {
  echo ready > "$FAIL"
  mark
  [ "$status" -eq 0 ]
  [ "$output" = "result=ERROR reason=ready" ]
  [[ $stderr == *"GraphQL: no permission"* ]]
}

@test "a failed read after the PR was marked ready says so, and a second run prints the line" {
  echo head > "$FAIL"
  mark --retrospective
  [ "$output" = "result=ERROR reason=pr-view marked_ready=1" ]
  : > "$FAIL"
  mark
  [ "${lines[1]}" = "$(arm "$COMMITTED")" ]
  [ "${lines[-1]}" = "result=OK head=$SHA was_draft=0" ]
}

@test "a failed read that marked nothing does not claim to have" {
  echo draft > "$FAIL"
  mark
  [ "$output" = "result=ERROR reason=pr-view" ]
  echo false > "$DRAFT_FILE"; echo head > "$FAIL"
  mark
  [ "$output" = "result=ERROR reason=pr-view" ]
  ! grep -q ready "$CALLS" || false
}

@test "--retrospective prints the prompt after the watch call, with the result line last" {
  load retrospective-nonce
  mark --retrospective
  [ "${lines[1]}" = "$(arm "$NOW")" ]
  [ "${lines[2]}" = "── retrospective ──" ]
  [[ ${lines[3]} =~ ^usage-[0-9a-f]{16}$ ]]
  [ "${lines[4]}" = "script=$SCRIPTS/write-retrospective.sh" ]
  [ "${lines[5]}" = "## The prompt" ]
  [ "${lines[-1]}" = "result=OK head=$SHA was_draft=1" ]
  # The real clock, which names the file.
  rm "$STUB/date"; hash -r
  accepts_printed_nonce "$output"
}

@test "bad arguments mark nothing" {
  local args
  for args in "o/r 7" "o/r 7 --round-dir=" "r 7 --round-dir=/d" "o/r x --round-dir=/d" \
              "o/r 7 8 --round-dir=/d" "o/r 7 --round-dir=/d --other"; do
    # shellcheck disable=SC2086  # split into arguments on purpose
    run "$MARK" $args
    [ "$output" = "result=ERROR reason=bad-args" ] || { echo "$args: $output"; false; }
  done
  [ ! -s "$CALLS" ]
}

@test "another forge is refused" {
  FORGE=gitlab mark
  [ "$output" = "result=ERROR reason=unsupported-forge" ]
}
