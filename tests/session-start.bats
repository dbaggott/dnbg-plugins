#!/usr/bin/env bats
#
# The changes a session start owes, made by inject-rules.sh before it reads an
# option: dnbg's directories moved to their `dnbg-plugins` names, and the
# options Claude Code kept imported into the options file, each told to the
# user as a `systemMessage`. Each runs a copy of the hooks and scripts
# (role-tree.bash) with a HOME of its own, since the hook moves `~/.claude/dnbg`.

load role-tree

setup() {
  make_role_tree
  HOOK="$TREE/hooks/inject-rules.sh"
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  export CLAUDE_CONFIG_DIR="$HOME/.claude"
  unset CLAUDE_CODE_ENTRYPOINT NO_COLOR XDG_DATA_HOME CLAUDE_PLUGIN_ROOT
}

# The hook's systemMessage, or nothing when it printed plain text.
message() { jq -er '.systemMessage' <<<"$output" 2>/dev/null || true; }

# --- the options import ---------------------------------------------------------

OPTIONS_FILE() { printf '%s/dnbg-plugins/config.json' "$XDG_CONFIG_HOME"; }

claude_settings() {  # <pluginConfigs json>
  mkdir -p "$CLAUDE_CONFIG_DIR"
  jq -n --argjson p "$1" '{pluginConfigs: $p}' > "$CLAUDE_CONFIG_DIR/settings.json"
}

@test "settings made in Claude Code are imported per plugin, with one notice line naming the file" {
  claude_settings '{"dnbg-workflow@dnbg": {"options": {"owners": "acme", "version_stamp": "true"}},
                    "dnbg-work-summary@dnbg": {"options": {"owners": "other"}}}'
  run "$HOOK"
  [ "$status" -eq 0 ]
  [ "$(jq -cS . "$(OPTIONS_FILE)")" = '{"dnbg-work-summary":{"owners":"other"},"dnbg-workflow":{"owners":"acme","version_stamp":"true"}}' ]
  [ "$(message)" = "NOTICE: dnbg's settings now live in $(OPTIONS_FILE), copied from your Claude Code plugin settings. Change them there or with /dnbg-workflow:setup." ]
  run "$HOOK"
  [ -z "$(message)" ]
}

@test "the rules the same session start emits are read after the import" {
  claude_settings '{"dnbg-workflow@dnbg": {"options": {"worktree_path": "wt", "owners": ""}}}'
  export CLAUDE_PLUGIN_ROOT="$TREE"
  echo '## Test rule' > "$TREE/always-on-rules.md"
  run "$HOOK"
  [ "$(jq -c '."dnbg-workflow"' "$(OPTIONS_FILE)")" = '{"worktree_path":"wt"}' ]
  [[ "$(jq -r '.hookSpecificOutput.additionalContext' <<<"$output")" == *'**Worktrees live in `wt/`**'* ]]
  [ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$output")" = SessionStart ]
}


@test "an options file that is not a JSON object of sections is a warning the user sees, every session" {
  mkdir -p "$(dirname "$(OPTIONS_FILE)")"
  echo '{"dnbg-workflow": {"owners": "acme",}}' > "$(OPTIONS_FILE)"
  run "$HOOK"
  [ "$(message)" = "WARNING: dnbg could not read its settings file $(OPTIONS_FILE), which must be a JSON object with a section per plugin, so every dnbg-workflow setting in it is ignored, and no repo it names is covered. Fix it, or remove it and run /dnbg-workflow:setup." ]
}

# --- the directory moves ----------------------------------------------------------

OLD_DATA() { printf '%s/.claude/dnbg' "$HOME"; }
NEW_DATA() { printf '%s/.local/share/dnbg-plugins' "$HOME"; }
OLD_CONFIG() { printf '%s/dnbg' "$XDG_CONFIG_HOME"; }
NEW_CONFIG() { printf '%s/dnbg-plugins' "$XDG_CONFIG_HOME"; }

@test "the old data directory is moved to the default and left as a link to it" {
  export DNBG_WORKFLOW_OWNERS=acme
  mkdir -p "$(OLD_DATA)/findings/acme/r"
  echo entry > "$(OLD_DATA)/findings/acme/r/one.md"
  run "$HOOK"
  [ "$(message)" = "NOTICE: dnbg moved its files from $(OLD_DATA) to $(NEW_DATA), and left $(OLD_DATA) as a link to it." ]
  [ -L "$(OLD_DATA)" ] && [ "$(readlink "$(OLD_DATA)")" = "$(NEW_DATA)" ]
  [ "$(cat "$(NEW_DATA)/findings/acme/r/one.md")" = entry ]
  # Through the link, a session still on an older release writes into it.
  [ "$(cat "$(OLD_DATA)/findings/acme/r/one.md")" = entry ]
}

@test "the old config directory moves first, and its role configuration is read from the new one" {
  export DNBG_WORKFLOW_OWNERS=acme
  mkdir -p "$(OLD_CONFIG)/reviewer"
  echo '{"app_id": 42, "slug": "agent-reviewer-x"}' > "$(OLD_CONFIG)/reviewer/config.json"
  claude_settings '{"dnbg-workflow@dnbg": {"options": {"owners": "acme"}}}'
  run "$HOOK"
  [ "$(message | sed -n 1p)" = "NOTICE: dnbg moved its settings from $(OLD_CONFIG) to $(NEW_CONFIG), and left $(OLD_CONFIG) as a link to it." ]
  [[ "$(message | sed -n 2p)" == "NOTICE: dnbg's settings now live in $(NEW_CONFIG)/config.json"* ]]
  [ -L "$(OLD_CONFIG)" ] && [ -f "$(NEW_CONFIG)/reviewer/config.json" ] && [ -f "$(NEW_CONFIG)/config.json" ]
  . "$TREE/scripts/lib-role.sh"
  [ "$(role_config_dir reviewer)" = "$(NEW_CONFIG)/reviewer" ]
}

@test "an existing link at the old path is a move already made" {
  export DNBG_WORKFLOW_OWNERS=acme
  mkdir -p "$(NEW_DATA)" "$HOME/.claude" "$(NEW_CONFIG)"
  ln -s "$(NEW_DATA)" "$(OLD_DATA)"
  ln -s "$(NEW_CONFIG)" "$(OLD_CONFIG)"
  run "$HOOK"
  [ -z "$(message)" ]
  [ -L "$(OLD_DATA)" ] && [ -d "$(NEW_DATA)" ] && [ -L "$(OLD_CONFIG)" ]
}

@test "with both directories real, nothing moves and the warning names both" {
  export DNBG_WORKFLOW_OWNERS=acme
  mkdir -p "$(OLD_DATA)/a" "$(NEW_DATA)/b" "$(OLD_CONFIG)/c" "$(NEW_CONFIG)/d"
  run "$HOOK"
  [ "$(message | sed -n 1p)" = "WARNING: dnbg found its settings in both $(OLD_CONFIG) and $(NEW_CONFIG), so it moved neither. It uses $(NEW_CONFIG): move what you want to keep out of $(OLD_CONFIG), then delete $(OLD_CONFIG)." ]
  [ "$(message | sed -n 2p)" = "WARNING: dnbg found its files in both $(OLD_DATA) and $(NEW_DATA), so it moved neither. It uses $(NEW_DATA): move what you want to keep out of $(OLD_DATA), then delete $(OLD_DATA)." ]
  [ -d "$(OLD_DATA)/a" ] && [ ! -L "$(OLD_DATA)" ] && [ -d "$(NEW_DATA)/b" ] && [ ! -L "$(OLD_CONFIG)" ]
}

@test "the data move reads no plugin's options, and a data_dir set to the old path still reaches its files" {
  export DNBG_WORKFLOW_OWNERS=acme
  mkdir -p "$(OLD_DATA)/findings" "$(dirname "$(OPTIONS_FILE)")"
  echo '{"dnbg-workflow": {"data_dir": "~/.claude/dnbg"}, "dnbg-comforts": {"data_dir": "~/.claude/dnbg"}}' > "$(OPTIONS_FILE)"
  run "$HOOK"
  [[ "$(message)" == "NOTICE: dnbg moved its files from $(OLD_DATA)"* ]]
  local dir
  dir=$("$TREE/scripts/options.sh" findings_dir)
  [ "$dir" = '~/.claude/dnbg/findings' ]
  [ -d "$HOME/${dir#\~/}" ]
}

@test "an empty directory at the new path does not stop the move" {
  export DNBG_WORKFLOW_OWNERS=acme
  mkdir -p "$(OLD_DATA)/a" "$(NEW_DATA)"
  run "$HOOK"
  [[ "$(message)" == "NOTICE: dnbg moved its files"* ]]
  [ -d "$(NEW_DATA)/a" ] && [ -L "$(OLD_DATA)" ]
}

@test "the move goes to XDG_DATA_HOME when that names the default" {
  export DNBG_WORKFLOW_OWNERS=acme
  mkdir -p "$(OLD_DATA)/a"
  XDG_DATA_HOME="$BATS_TEST_TMPDIR/data" run "$HOOK"
  [ -d "$BATS_TEST_TMPDIR/data/dnbg-plugins/a" ]
  [ "$(readlink "$(OLD_DATA)")" = "$BATS_TEST_TMPDIR/data/dnbg-plugins" ]
}

@test "with nothing to change, the output is the plain rules it always was" {
  export CLAUDE_PLUGIN_ROOT="$TREE"
  echo '## Test rule' > "$TREE/always-on-rules.md"
  run "$HOOK"
  [[ "$output" == '## Test rule'* ]]
  [ -z "$(message)" ]
}

@test "until the config directory has moved, role configuration is read from the old one" {
  mkdir -p "$XDG_CONFIG_HOME/dnbg/reviewer"
  . "$TREE/scripts/lib-role.sh"
  [ "$(role_config_dir reviewer)" = "$XDG_CONFIG_HOME/dnbg/reviewer" ]
  run "$HOOK"
  [ "$(role_config_dir reviewer)" = "$XDG_CONFIG_HOME/dnbg-plugins/reviewer" ]
}

@test "a write before the config directory moved moves it first" {
  mkdir -p "$XDG_CONFIG_HOME/dnbg/reviewer"
  run "$TREE/scripts/options-admin.sh" set dnbg-workflow owners acme
  [ "$status" -eq 0 ]
  [ -L "$XDG_CONFIG_HOME/dnbg" ] && [ -d "$XDG_CONFIG_HOME/dnbg-plugins/reviewer" ]
  [ "$(jq -c . "$XDG_CONFIG_HOME/dnbg-plugins/config.json")" = '{"dnbg-workflow":{"owners":"acme"}}' ]
}
