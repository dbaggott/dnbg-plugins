#!/usr/bin/env bats
#
# Tests for the orchestrator's decision on a ready PR. The author's context is
# read by the real context-size.sh from a transcript under a CLAUDE_CONFIG_DIR
# of the test's own.

ROOT="${BATS_TEST_DIRNAME}/../dnbg-workflow"
HANDOFF="$ROOT/scripts/ready-handoff.sh"

setup() {
  # An options file of the test's own, so the operator's cannot answer.
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"
  unset DNBG_WORKFLOW_DISPATCHED_HANDOFF_SIZE
  . "$ROOT/hooks/lib.sh"
  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/config"
  export CLAUDE_CODE_SESSION_ID=0b6c1e1a-1111-4222-8333-444455556666
  AGENTS="$CLAUDE_CONFIG_DIR/projects/-p/$CLAUDE_CODE_SESSION_ID/subagents"
  mkdir -p "$AGENTS"
}
context() { echo "{\"type\":\"assistant\",\"isSidechain\":true,\"message\":{\"usage\":{\"input_tokens\":$1}}}" > "$AGENTS/agent-a1.jsonl"; }

@test "a context at the default size or above goes to a shepherd, and one below carries on" {
  local size=$(option dispatched_handoff_size)
  context $((size + 1))
  run "$HANDOFF" --agent=a1
  [ "$status" -eq 0 ]
  [ "$output" = "result=OK next=SHEPHERD tokens=$((size + 1)) size=$size" ]
  context "$size"
  run "$HANDOFF" --agent=a1
  [ "$output" = "result=OK next=SHEPHERD tokens=$size size=$size" ]
  context $((size - 1))
  run "$HANDOFF" --agent=a1
  [ "$output" = "result=OK next=CARRY_ON tokens=$((size - 1)) size=$size" ]
}

@test "--size replaces the default" {
  context 500
  run "$HANDOFF" --agent=a1 --size=500
  [ "$output" = "result=OK next=SHEPHERD tokens=500 size=500" ]
  run "$HANDOFF" --agent=a1 --size=501
  [ "$output" = "result=OK next=CARRY_ON tokens=500 size=501" ]
}

@test "without --size, the dispatched_handoff_size in force is the size" {
  context 500
  DNBG_WORKFLOW_DISPATCHED_HANDOFF_SIZE=400 run "$HANDOFF" --agent=a1
  [ "$output" = "result=OK next=SHEPHERD tokens=500 size=400" ]
}

@test "a context that cannot be read goes to a shepherd, with the reason" {
  run "$HANDOFF" --agent=a1
  [ "$status" -eq 0 ]
  [ "$output" = "result=OK next=SHEPHERD tokens=unknown reason=no-transcript size=$(option dispatched_handoff_size)" ]
}

@test "a refused id is an error with no next=" {
  run "$HANDOFF" --agent=agent-a1
  [ "$status" -eq 0 ]
  grep -qx 'result=ERROR reason=bad-args' <<<"$output"
  [[ "$output" != *next=* ]]
}

@test "a missing id, a size that is no number, and an unknown flag are errors" {
  local args
  for args in "--size=5" "--agent=a1 --size=100K" "--agent=a1 --size=0" "--agent=a1 --size=" "--agent=a1 x"; do
    # shellcheck disable=SC2086  # Each case is a list of arguments.
    run "$HANDOFF" $args
    [ "$status" -eq 0 ]
    [ "${lines[0]}" = "result=ERROR reason=bad-args" ] || { echo "$args: $output"; false; }
    [[ "$output" != *next=* ]]
  done
}
