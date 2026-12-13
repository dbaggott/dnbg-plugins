#!/usr/bin/env bats
#
# Tests for the SessionStart setup nudge, and the options import and data
# directory move it makes first. Each runs a copy of the hooks and scripts
# beside its own roles/ (role-tree.bash), where the shipped reviewer role
# refuses to fall back and starts with no App. `claude` is a stub at a
# supported version, so the client on the developer's PATH decides nothing.
# HOME is the test's own: the hook moves `~/.claude/dnbg`.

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
  unset DNBG_OWNERS DNBG_SETUP_NOTICE CLAUDE_CODE_ENTRYPOINT NO_COLOR AI_AGENT XDG_DATA_HOME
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
  export DNBG_OWNERS=acme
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
  export DNBG_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  AI_AGENT=claude-code_2-1-197_harness run "$NUDGE"
  [[ "$(message)" == 'NOTICE: dnbg needs Claude Code 2.1.207 '* ]]
  AI_AGENT=claude-code_2-1-197_harness DNBG_SETUP_NOTICE=false run "$NUDGE"
  [ -z "$output" ]
}

@test "silent when owners is set and the reviewer configured" {
  export DNBG_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  run "$NUDGE"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "owners of separators alone is empty, as the hooks read it" {
  export DNBG_OWNERS=' , ' DNBG_REVIEWER_APP_ID=42
  run "$NUDGE"
  [ "$(message)" = "$NOTICE" ] || { echo "out: $output"; false; }
}

@test "printed while a tool the check looks for is missing" {
  export DNBG_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  local bin="$BATS_TEST_TMPDIR/noopenssl" b; mkdir -p "$bin"
  for b in bash env dirname basename grep sed awk cat tr head sort jq git python3 curl; do ln -sf "$(command -v "$b")" "$bin/$b"; done
  ln -sf "$STUB/gh" "$bin/gh"; ln -sf "$STUB/claude" "$bin/claude"
  run env PATH="$bin" "$TREE/scripts/setup-check.sh"
  [[ "$output" == *"result=OK setup=incomplete open=tools" ]] || { echo "$output"; false; }
  run env PATH="$bin" "$NUDGE"
  [ "$(message)" = "$NOTICE" ] || { echo "out: $output"; false; }
}

@test "silent with the notice turned off, whatever is incomplete" {
  DNBG_SETUP_NOTICE=false run "$NUDGE"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  DNBG_SETUP_NOTICE=False run "$NUDGE"
  [ -z "$output" ]
}

@test "the notice is on for any value but the negative" {
  local v
  for v in true '' yes; do
    DNBG_SETUP_NOTICE="$v" run "$NUDGE"
    [ "$(message)" = "$NOTICE" ]
  done
}

@test "a role that falls back does not print it" {
  export DNBG_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  run "$NUDGE"
  [ -z "$output" ]
  run "$TREE/scripts/as-role.sh" --fallbacks
  [ "$output" = "result=OK roles=author" ]
}

@test "printed on a resolver refusal, which leaves no role able to post" {
  export DNBG_OWNERS=acme DNBG_REVIEWER_APP_ID=42 DNBG_AUTHOR_APP_ID=42
  run "$NUDGE"
  [ "$(message)" = "$NOTICE" ] || { echo "out: $output"; false; }
}

@test "printed without jq, whatever owners holds" {
  local bin="$BATS_TEST_TMPDIR/nojq" b; mkdir -p "$bin"
  for b in bash dirname tr; do ln -sf "$(command -v "$b")" "$bin/$b"; done
  run env PATH="$bin" DNBG_OWNERS=acme "$NUDGE"
  [ "$status" -eq 0 ]
  [ "$output" = "{\"systemMessage\":\"$NOTICE\"}" ]
}

@test "silent when the check gives no result" {
  export DNBG_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  printf '#!/usr/bin/env bash\nexit 3\n' > "$TREE/scripts/setup-check.sh"
  run "$NUDGE"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "the manifest runs it at startup, and never for a subagent" {
  local hooks="$ROLE_ROOT/hooks/hooks.json"
  run jq -r '.hooks.SessionStart[] | select(.hooks[].command | endswith("/hooks/setup-nudge.sh")) | .matcher' "$hooks"
  [ "$output" = startup ]
  run jq -r '[.hooks | to_entries[] | select(.key != "SessionStart") | .value[].hooks[].command
              | select(endswith("/hooks/setup-nudge.sh"))] | length' "$hooks"
  [ "$output" = 0 ]
}

# --- the options import ---------------------------------------------------------

claude_settings() {  # <pluginConfigs json>
  mkdir -p "$CLAUDE_CONFIG_DIR"
  jq -n --argjson p "$1" '{pluginConfigs: $p}' > "$CLAUDE_CONFIG_DIR/settings.json"
}

@test "settings made in Claude Code are imported, with one notice line naming the file" {
  export DNBG_REVIEWER_APP_ID=42
  claude_settings '{"dnbg-workflow@dnbg": {"options": {"owners": "acme", "version_stamp": "true"}}}'
  run "$NUDGE"
  [ "$status" -eq 0 ]
  local file="$XDG_CONFIG_HOME/dnbg/config.json"
  [ "$(jq -c . "$file")" = '{"owners":"acme","version_stamp":"true"}' ]
  [ "$(message)" = "NOTICE: dnbg's settings now live in $file, copied from your Claude Code plugin settings. Change them there or with /dnbg-workflow:setup." ]
  run "$NUDGE"
  [ -z "$output" ]
}

@test "an import with owners empty still points at the setup command" {
  claude_settings '{"dnbg-workflow@dnbg": {"options": {"owners": "", "retrospectives": "true"}}}'
  run "$NUDGE"
  [ "$(jq -c . "$XDG_CONFIG_HOME/dnbg/config.json")" = '{"retrospectives":"true"}' ]
  [ "$(message | sed -n 2p)" = "$NOTICE" ]
  [ "$(message | wc -l | tr -d ' ')" -eq 2 ]
}

@test "the import notice is printed with the setup notice turned off" {
  export DNBG_REVIEWER_APP_ID=42
  claude_settings '{"dnbg-workflow@dnbg": {"options": {"setup_notice": "false"}}}'
  run "$NUDGE"
  [[ "$(message)" == "NOTICE: dnbg's settings now live in "* ]]
  [ "$(message | wc -l | tr -d ' ')" -eq 1 ]
}

# --- the data directory move -----------------------------------------------------

OLD_DIR() { printf '%s/.claude/dnbg' "$HOME"; }
NEW_DIR() { printf '%s/.local/share/dnbg' "$HOME"; }

@test "the old data directory is moved to the default and left as a link to it" {
  export DNBG_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  mkdir -p "$(OLD_DIR)/findings/acme/r"
  echo entry > "$(OLD_DIR)/findings/acme/r/one.md"
  run "$NUDGE"
  [ "$(message)" = "NOTICE: dnbg moved its files from $(OLD_DIR) to $(NEW_DIR), and left $(OLD_DIR) as a link to it." ]
  [ -L "$(OLD_DIR)" ] && [ "$(readlink "$(OLD_DIR)")" = "$(NEW_DIR)" ]
  [ "$(cat "$(NEW_DIR)/findings/acme/r/one.md")" = entry ]
  # Through the link, a session still on an older release writes into it.
  [ "$(cat "$(OLD_DIR)/findings/acme/r/one.md")" = entry ]
}

@test "an existing link at the old path is a move already made" {
  export DNBG_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  mkdir -p "$(NEW_DIR)" "$HOME/.claude"
  ln -s "$(NEW_DIR)" "$(OLD_DIR)"
  run "$NUDGE"
  [ -z "$output" ]
  [ -L "$(OLD_DIR)" ] && [ -d "$(NEW_DIR)" ]
}

@test "with both directories real, nothing moves and the warning names both" {
  export DNBG_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  mkdir -p "$(OLD_DIR)/a" "$(NEW_DIR)/b"
  run "$NUDGE"
  [ "$(message)" = "WARNING: dnbg found its files in both $(OLD_DIR) and $(NEW_DIR), so it moved neither. It uses $(NEW_DIR): move what you want to keep out of $(OLD_DIR), then delete $(OLD_DIR)." ]
  [ -d "$(OLD_DIR)/a" ] && [ ! -L "$(OLD_DIR)" ] && [ -d "$(NEW_DIR)/b" ]
}

@test "a data directory the user set is never moved, even one the loader rejects" {
  export DNBG_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  mkdir -p "$(OLD_DIR)/a"
  local v
  for v in '~/.claude/dnbg' '~/elsewhere' 'relative'; do
    DNBG_DATA_DIR="$v" run "$NUDGE"
    [ -z "$output" ]
    [ -d "$(OLD_DIR)/a" ] && [ ! -L "$(OLD_DIR)" ] && [ ! -e "$(NEW_DIR)" ]
  done
  mkdir -p "$XDG_CONFIG_HOME/dnbg"
  echo '{"data_dir": "~/.claude/dnbg"}' > "$XDG_CONFIG_HOME/dnbg/config.json"
  run "$NUDGE"
  [ -z "$output" ] && [ ! -L "$(OLD_DIR)" ]
}

@test "the move goes to XDG_DATA_HOME when that names the default" {
  export DNBG_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  mkdir -p "$(OLD_DIR)/a"
  XDG_DATA_HOME="$BATS_TEST_TMPDIR/data" run "$NUDGE"
  [ -d "$BATS_TEST_TMPDIR/data/dnbg/a" ]
  [ "$(readlink "$(OLD_DIR)")" = "$BATS_TEST_TMPDIR/data/dnbg" ]
}

@test "an empty directory at the new path does not stop the move" {
  export DNBG_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  mkdir -p "$(OLD_DIR)/a" "$(NEW_DIR)"
  run "$NUDGE"
  [[ "$(message)" == "NOTICE: dnbg moved its files"* ]]
  [ -d "$(NEW_DIR)/a" ] && [ -L "$(OLD_DIR)" ]
}

@test "an options file that is not a JSON object is a warning the user sees" {
  export DNBG_REVIEWER_APP_ID=42
  mkdir -p "$XDG_CONFIG_HOME/dnbg"
  echo '{"owners": "acme",}' > "$XDG_CONFIG_HOME/dnbg/config.json"
  run "$NUDGE"
  [ "$(message | sed -n 1p)" = "WARNING: dnbg's settings file $XDG_CONFIG_HOME/dnbg/config.json is not a JSON object, so every setting in it is ignored, and no repo it names is covered. Fix it, or remove it and run /dnbg-workflow:setup." ]
  [ "$(message | sed -n 2p)" = "$NOTICE" ]
}
