#!/usr/bin/env bats
#
# Tests for the SessionStart setup nudge. Each runs a copy of the hooks and
# scripts beside its own roles/ (role-tree.bash), where the shipped reviewer
# role refuses to fall back and starts with no App. `claude` is a stub at a
# supported version, so the client on the developer's PATH decides nothing.

load role-tree

setup() {
  make_role_tree
  stub_forge
  add_role author operator
  NUDGE="$TREE/hooks/setup-nudge.sh"
  printf '#!/usr/bin/env bash\necho "2.1.311 (Claude Code)"\n' > "$STUB/claude"
  chmod +x "$STUB/claude"
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  export CLAUDE_CONFIG_DIR="$HOME/.claude"
  unset DNBG_WORKFLOW_OWNERS DNBG_WORKFLOW_SETUP_NOTICE CLAUDE_CODE_ENTRYPOINT NO_COLOR AI_AGENT XDG_DATA_HOME
}

message() { jq -er '.systemMessage' <<<"$output"; }
NOTICE='NOTICE: Run /dnbg-workflow:setup to finish configuration.'

@test "a fresh install is pointed at the setup command, in one line and with no network call" {
  run "$NUDGE"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 1 ]
  [ "$(message)" = "$NOTICE" ] || { echo "out: $output"; false; }
  # Reading the stored login is the one `gh` call, and it is local.
  ! grep -v '^gh auth token ' "$NET_LOG"
}

@test "it goes to the user alone: the output carries nothing for the model's context" {
  run "$NUDGE"
  [ "$(jq -c 'keys' <<<"$output")" = '["systemMessage"]' ]
}

@test "printed with owners set while the reviewer has no App" {
  export DNBG_WORKFLOW_OWNERS=acme
  run "$NUDGE"
  [ "$(message)" = "$NOTICE" ] || { echo "out: $output"; false; }
}

@test "printed with the reviewer configured while owners is empty" {
  export DNBG_REVIEWER_APP_ID=42
  run "$NUDGE"
  [ "$(message)" = "$NOTICE" ] || { echo "out: $output"; false; }
}

@test "the terminal client gets it in bold yellow, as valid JSON, unless NO_COLOR is set" {
  export CLAUDE_CODE_ENTRYPOINT=cli
  run "$NUDGE"
  [ "$(message)" = $'\033[1;33m'"$NOTICE"$'\033[0m' ]
  NO_COLOR=1 run "$NUDGE"
  [ "$(message)" = "$NOTICE" ] || { echo "out: $output"; false; }
  CLAUDE_CODE_ENTRYPOINT=sdk-ts run "$NUDGE"
  [ "$(message)" = "$NOTICE" ] || { echo "out: $output"; false; }
}

@test "a client below the floor is told to update, in place of the setup command" {
  AI_AGENT=claude-code_2-1-197_harness run "$NUDGE"
  [ "$status" -eq 0 ]
  [ "$(message)" = 'NOTICE: dnbg needs Claude Code 2.1.207 or newer, and this is 2.1.197. Run `claude update` in a terminal.' ]
  export DNBG_WORKFLOW_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  AI_AGENT=claude-code_2-1-197_harness run "$NUDGE"
  [[ "$(message)" == 'NOTICE: dnbg needs Claude Code 2.1.207 '* ]]
  AI_AGENT=claude-code_2-1-197_harness DNBG_WORKFLOW_SETUP_NOTICE=false run "$NUDGE"
  [ -z "$output" ]
  printf '#!/usr/bin/env bash\necho "2.1.200 (Claude Code)"\n' > "$STUB/claude"
  run "$NUDGE"
  [ "$(message)" = 'NOTICE: dnbg needs Claude Code 2.1.207 or newer, and this is 2.1.200. Run `claude update` in a terminal.' ]
}

@test "silent when owners is set and the reviewer configured" {
  export DNBG_WORKFLOW_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  run "$NUDGE"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "owners of separators alone is empty, as the hooks read it" {
  export DNBG_WORKFLOW_OWNERS=' , ' DNBG_REVIEWER_APP_ID=42
  run "$NUDGE"
  [ "$(message)" = "$NOTICE" ] || { echo "out: $output"; false; }
}

@test "printed while a tool the check looks for is missing" {
  export DNBG_WORKFLOW_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  local bin="$BATS_TEST_TMPDIR/noopenssl" b; mkdir -p "$bin"
  for b in bash env dirname basename grep sed awk cat tr head sort jq git python3 curl; do ln -sf "$(command -v "$b")" "$bin/$b"; done
  ln -sf "$STUB/gh" "$bin/gh"; ln -sf "$STUB/claude" "$bin/claude"
  run env PATH="$bin" "$TREE/scripts/setup-check.sh"
  [[ "$output" == *"result=OK setup=incomplete open=tools" ]] || { echo "$output"; false; }
  run env PATH="$bin" "$NUDGE"
  [ "$(message)" = "$NOTICE" ] || { echo "out: $output"; false; }
}

@test "silent with the notice turned off, whatever is incomplete" {
  DNBG_WORKFLOW_SETUP_NOTICE=false run "$NUDGE"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  DNBG_WORKFLOW_SETUP_NOTICE=False run "$NUDGE"
  [ -z "$output" ]
}

@test "the notice is on for any value but the negative" {
  local v
  for v in true '' yes; do
    DNBG_WORKFLOW_SETUP_NOTICE="$v" run "$NUDGE"
    [ "$(message)" = "$NOTICE" ]
  done
}

@test "a role that falls back does not print it" {
  export DNBG_WORKFLOW_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  run "$NUDGE"
  [ -z "$output" ]
  run "$TREE/scripts/as-role.sh" --fallbacks
  [ "$output" = "result=OK roles=author" ]
}

@test "printed on a resolver refusal, which leaves no role able to post" {
  export DNBG_WORKFLOW_OWNERS=acme DNBG_REVIEWER_APP_ID=42 DNBG_AUTHOR_APP_ID=42
  run "$NUDGE"
  [ "$(message)" = "$NOTICE" ] || { echo "out: $output"; false; }
}

@test "printed without jq, whatever owners holds" {
  local bin="$BATS_TEST_TMPDIR/nojq" b; mkdir -p "$bin"
  for b in bash dirname tr; do ln -sf "$(command -v "$b")" "$bin/$b"; done
  run env PATH="$bin" DNBG_WORKFLOW_OWNERS=acme "$NUDGE"
  [ "$status" -eq 0 ]
  [ "$output" = "{\"systemMessage\":\"$NOTICE\"}" ]
}

@test "silent when the check gives no result" {
  export DNBG_WORKFLOW_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  printf '#!/usr/bin/env bash\nexit 3\n' > "$TREE/scripts/setup-check.sh"
  run "$NUDGE"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "the manifest runs it at startup, and never for a subagent" {
  local hooks="$ROLE_ROOT/hooks/claude-hooks.json"
  run jq -r '.hooks.SessionStart[] | select(.hooks[].command | endswith("/hooks/adapters/claude.sh run setup-nudge.sh")) | .matcher' "$hooks"
  [ "$output" = startup ]
  run jq -r '[.hooks | to_entries[] | select(.key != "SessionStart") | .value[].hooks[].command
              | select(endswith("/hooks/adapters/claude.sh run setup-nudge.sh"))] | length' "$hooks"
  [ "$output" = 0 ]
}
