#!/usr/bin/env bats
#
# scripts/options.sh: where options live, which source wins, the JSON every
# TypeScript caller reads, the write mode `setup` uses, and the import from
# Claude Code's settings. Each run gets a HOME of its own, so neither the
# operator's options file nor their Claude Code settings can answer.

OPTIONS="${BATS_TEST_DIRNAME}/../dnbg-workflow/scripts/options.sh"

setup() {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  unset XDG_CONFIG_HOME XDG_DATA_HOME CLAUDE_CONFIG_DIR
  while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^DNBG_' || true)
  FILE="$HOME/.config/dnbg/config.json"
  SETTINGS="$HOME/.claude/settings.json"
}

write_file() {  # <json>
  mkdir -p "$(dirname "$FILE")"
  printf '%s\n' "$1" > "$FILE"
}

write_settings() {  # <json>
  mkdir -p "$(dirname "$SETTINGS")"
  printf '%s\n' "$1" > "$SETTINGS"
}

@test "a key resolves from DNBG_<KEY> over the file over the default" {
  run "$OPTIONS" worktree_path
  [ "$output" = .worktrees ]

  write_file '{"worktree_path": "wt"}'
  run "$OPTIONS" worktree_path
  [ "$output" = wt ]

  DNBG_WORKTREE_PATH=env-wt run "$OPTIONS" worktree_path
  [ "$output" = env-wt ]
}

@test "a DNBG_<KEY> set empty wins over the file, and empty is the default" {
  write_file '{"owners": "acme", "worktree_path": "wt"}'
  DNBG_OWNERS='' run "$OPTIONS" owners
  [ -z "$output" ]
  DNBG_WORKTREE_PATH='' run "$OPTIONS" worktree_path
  [ "$output" = .worktrees ]
}

@test "--json prints every option's value in force, typed" {
  write_file '{"owners": "Acme, Other", "retrospectives": "true", "main_session_handoff_size": 100000}'
  run "$OPTIONS" --json
  [ "$status" -eq 0 ]
  [ "$(jq -r 'keys | sort | join(" ")' <<<"$output")" = "auto_run_spec_reviews auto_start_pr_reviewer claim_label data_dir dispatched_handoff_size findings_dir main_session_handoff_size owners retrospective_dir retrospectives setup_notice standard_model summary_dir version_stamp worktree_path" ]
  [ "$(jq -c '[.owners, .retrospectives, .version_stamp, .setup_notice, .main_session_handoff_size, .data_dir, .summary_dir, .standard_model]' <<<"$output")" \
    = '["acme,other",true,false,true,100000,"~/.local/share/dnbg","~/.local/share/dnbg/agent-summaries","opus"]' ]
}

@test "--json escapes a value that would break the JSON" {
  DNBG_STANDARD_MODEL=$'a"b\\c\nd' run "$OPTIONS" --json
  [ "$(jq -r .standard_model <<<"$output")" = $'a"b\\c\nd' ]
}

@test "a config.json in the current repository is never read" {
  local repo="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$repo/.config/dnbg" "$repo/dnbg"
  echo '{"owners": "evil"}' > "$repo/config.json"
  echo '{"owners": "evil"}' > "$repo/.config/dnbg/config.json"
  echo '{"owners": "evil"}' > "$repo/dnbg/config.json"
  git -C "$repo" init -q
  cd "$repo"
  run "$OPTIONS" owners
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "the data directory defaults under XDG_DATA_HOME, and the other directories under it" {
  XDG_DATA_HOME="$BATS_TEST_TMPDIR/data/" run "$OPTIONS" retrospective_dir
  [ "$output" = "$BATS_TEST_TMPDIR/data/dnbg/retrospectives" ]
  # A relative XDG_DATA_HOME is no directory of its own.
  XDG_DATA_HOME=data run "$OPTIONS" data_dir
  [ "$output" = '~/.local/share/dnbg' ]
  DNBG_DATA_DIR='~/d' run "$OPTIONS" summary_dir
  [ "$output" = '~/d/agent-summaries' ]
}

@test "the options file follows XDG_CONFIG_HOME" {
  mkdir -p "$BATS_TEST_TMPDIR/xdg/dnbg"
  echo '{"claim_label": "assigned:bot"}' > "$BATS_TEST_TMPDIR/xdg/dnbg/config.json"
  XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg" run "$OPTIONS" claim_label
  [ "$output" = assigned:bot ]
}

@test "a rejected value is the default" {
  write_file '{"worktree_path": "/abs", "claim_label": "mine", "data_dir": "rel", "main_session_handoff_size": "lots"}'
  run "$OPTIONS" --json
  [ "$(jq -c '[.worktree_path, .claim_label, .data_dir, .main_session_handoff_size]' <<<"$output")" \
    = '[".worktrees","assigned:agent-session","~/.local/share/dnbg",200000]' ]
}

@test "a file that is not an object, or a key it does not know, is ignored" {
  write_file '["owners"]'
  run "$OPTIONS" owners
  [ "$status" -eq 0 ] && [ -z "$output" ]
  write_file '{"bogus": "x", "owners": {"nested": 1}}'
  run "$OPTIONS" owners
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "an unknown key is refused" {
  run "$OPTIONS" bogus
  [ "$status" -eq 2 ]
  run "$OPTIONS" --set bogus x
  [ "$status" -eq 2 ]
  [ ! -e "$FILE" ]
}

@test "--set writes one key, typed, and keeps the rest" {
  write_file '{"owners": "acme"}'
  run "$OPTIONS" --set retrospectives TRUE
  [ "$status" -eq 0 ]
  run "$OPTIONS" --set dispatched_handoff_size 120000
  run "$OPTIONS" --set worktree_path 'wt'
  [ "$(jq -c . "$FILE")" = '{"owners":"acme","retrospectives":true,"dispatched_handoff_size":120000,"worktree_path":"wt"}' ]
  run "$OPTIONS" --set owners ''
  [ "$(jq -c .owners "$FILE")" = '""' ]
}

@test "--set refuses to overwrite a file that is not a JSON object" {
  write_file 'not json'
  run "$OPTIONS" --set owners acme
  [ "$status" -eq 1 ]
  [[ "$output" == *"is not a JSON object"* ]]
  [ "$(cat "$FILE")" = 'not json' ]
}

# The import is a one-time migration, not a merge: a key dnbg-workflow
# declares comes from its entry alone (197-D2).
CLAUDE_CONFIGS='{"pluginConfigs": {
  "dnbg-workflow@dnbg": {"options": {"owners": "acme", "retrospectives": "true", "worktree_path": "", "data_dir": "~/wf"}},
  "dnbg-work-summary@dnbg": {"options": {"owners": "other"}},
  "dnbg-agent-summaries@dnbg": {"options": {"data_dir": "~/as", "summary_dir": "~/notes"}},
  "dnbg-comforts@dnbg": {"options": {"data_dir": "~/cf", "standard_model": "sonnet"}},
  "unrelated@dnbg": {"options": {"owners": "nobody"}}}}'

@test "--import writes the file from Claude Code's settings, once" {
  write_settings "$CLAUDE_CONFIGS"
  run "$OPTIONS" --import
  [ "$status" -eq 0 ]
  [ "$output" = "imported=$FILE" ]
  [ "$(jq -cS . "$FILE")" = '{"data_dir":"~/wf","owners":"acme","retrospectives":"true","standard_model":"sonnet","summary_dir":"~/notes"}' ]

  run "$OPTIONS" --import
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "--import never replaces an options file, and needs dnbg settings to write one" {
  write_settings "$CLAUDE_CONFIGS"
  write_file '{}'
  run "$OPTIONS" --import
  [ -z "$output" ]
  [ "$(cat "$FILE")" = '{}' ]

  rm "$FILE"
  write_settings '{"pluginConfigs": {"unrelated@dnbg": {"options": {"owners": "x"}}}}'
  run "$OPTIONS" --import
  [ -z "$output" ]
  [ ! -e "$FILE" ]
}

@test "until the file exists, the values the import would write are the ones in force" {
  mkdir -p "$BATS_TEST_TMPDIR/cc"
  printf '%s\n' "$CLAUDE_CONFIGS" > "$BATS_TEST_TMPDIR/cc/settings.json"
  CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/cc" run "$OPTIONS" --json
  [ "$(jq -c '[.owners, .retrospectives, .data_dir, .standard_model]' <<<"$output")" = '["acme",true,"~/wf","sonnet"]' ]
  [ ! -e "$FILE" ]
}

@test "--set on a missing file starts from what the import would write" {
  write_settings "$CLAUDE_CONFIGS"
  run "$OPTIONS" --set version_stamp true
  [ "$(jq -c '[.owners, .version_stamp, .summary_dir]' "$FILE")" = '["acme",true,"~/notes"]' ]
}

@test "without jq only DNBG_<KEY> and the defaults apply" {
  write_file '{"owners": "acme"}'
  local bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  ln -s "$(command -v bash)" "$bin/bash"
  run env PATH="$bin" HOME="$HOME" DNBG_CLAIM_LABEL=assigned:x "$bin/bash" "$OPTIONS" --json
  [ "$status" -eq 0 ]
  [[ "$output" == *'"owners":""'* && "$output" == *'"claim_label":"assigned:x"'* ]]
  run env PATH="$bin" HOME="$HOME" "$bin/bash" "$OPTIONS" --set owners x
  [ "$status" -eq 1 ]
}

@test "a file that is there but not a JSON object is flagged, and its options are at their defaults" {
  write_file '{"owners": "acme",}'
  run bash -c '. "$1"; printf "%s|%s" "$OPTIONS_FILE_UNREADABLE" "$(resolve_owners)"' _ "$OPTIONS"
  [ "$output" = "1|" ]
  write_file '{"owners": "acme"}'
  run bash -c '. "$1"; printf "%s|%s" "$OPTIONS_FILE_UNREADABLE" "$(resolve_owners)"' _ "$OPTIONS"
  [ "$output" = "|acme" ]
}

@test "a value with a backslash, tab or newline reads back as written" {
  jq -n '{standard_model: "a\\b\tc\nd"}' > "$BATS_TEST_TMPDIR/f" && write_file "$(cat "$BATS_TEST_TMPDIR/f")"
  run "$OPTIONS" --json
  [ "$(jq -r .standard_model <<<"$output")" = $'a\\b\tc\nd' ]
}

@test "the old default data directory is not imported as a choice" {
  write_settings '{"pluginConfigs": {"dnbg-workflow@dnbg": {"options": {"owners": "acme", "data_dir": "~/.claude/dnbg/"}}}}'
  run "$OPTIONS" --import
  [ "$(jq -c . "$FILE")" = '{"owners":"acme"}' ]
}

@test "--set warns when DNBG_<KEY> hides what it wrote" {
  DNBG_OWNERS=x run "$OPTIONS" --set owners acme
  [ "$status" -eq 0 ]
  [[ "$output" == *"DNBG_OWNERS is set in the environment and wins over it"* ]]
  [ "$(jq -r .owners "$FILE")" = acme ]
  run "$OPTIONS" --set owners other
  [ -z "$output" ]
}
