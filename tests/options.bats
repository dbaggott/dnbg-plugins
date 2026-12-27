#!/usr/bin/env bats
#
# The resolver every dnbg plugin with options ships (scripts/options.sh), each
# plugin's copy beside its own declarations, and dnbg-workflow's
# options-admin.sh: the write mode, the import from Claude Code's settings and
# the directory moves. Each run gets a HOME of its own, so neither the
# operator's options file nor their Claude Code settings can answer.

bats_require_minimum_version 1.5.0

ROOT="${BATS_TEST_DIRNAME}/.."
WORKFLOW="$ROOT/dnbg-workflow/scripts/options.sh"
SUMMARIES="$ROOT/dnbg-agent-summaries/scripts/options.sh"
COMFORTS="$ROOT/dnbg-comforts/scripts/options.sh"
RECAP="$ROOT/dnbg-work-summary/scripts/options.sh"
ADMIN="$ROOT/dnbg-workflow/scripts/options-admin.sh"

setup() {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  unset XDG_CONFIG_HOME XDG_DATA_HOME CLAUDE_CONFIG_DIR
  while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^DNBG_' || true)
  FILE="$HOME/.config/dnbg-plugins/config.json"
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

# --- resolving ------------------------------------------------------------------

@test "a key resolves from DNBG_<PLUGIN>_<KEY> over the plugin's section over the default" {
  run "$WORKFLOW" worktree_path
  [ "$output" = .worktrees ]

  write_file '{"dnbg-workflow": {"worktree_path": "wt"}}'
  run "$WORKFLOW" worktree_path
  [ "$output" = wt ]

  DNBG_WORKFLOW_WORKTREE_PATH=env-wt run "$WORKFLOW" worktree_path
  [ "$output" = env-wt ]
}

@test "a variable set empty wins over the file, and empty is the default" {
  write_file '{"dnbg-workflow": {"owners": "acme", "worktree_path": "wt"}}'
  DNBG_WORKFLOW_OWNERS='' run "$WORKFLOW" owners
  [ -z "$output" ]
  DNBG_WORKFLOW_WORKTREE_PATH='' run "$WORKFLOW" worktree_path
  [ "$output" = .worktrees ]
}

@test "each plugin reads only its own section and its own variables" {
  write_file '{"dnbg-workflow": {"owners": "acme", "data_dir": "~/wf"},
               "dnbg-work-summary": {"owners": "other"},
               "dnbg-agent-summaries": {"data_dir": "~/as"}}'
  run "$WORKFLOW" owners; [ "$output" = acme ]
  run "$RECAP" owners; [ "$output" = other ]
  run "$WORKFLOW" data_dir; [ "$output" = '~/wf' ]
  run "$SUMMARIES" summary_dir; [ "$output" = '~/as/agent-summaries' ]
  run "$COMFORTS" data_dir; [ "$output" = '~/.local/share/dnbg-plugins' ]

  DNBG_WORKFLOW_DATA_DIR=/wf DNBG_COMFORTS_DATA_DIR=/cf run "$SUMMARIES" data_dir
  [ "$output" = '~/as' ]
  DNBG_COMFORTS_DATA_DIR=/cf run "$COMFORTS" data_dir
  [ "$output" = /cf ]
  DNBG_AGENT_SUMMARIES_SUMMARY_DIR=/notes run "$SUMMARIES" summary_dir
  [ "$output" = /notes ]
  DNBG_WORK_SUMMARY_OWNERS=x run "$WORKFLOW" owners
  [ "$output" = acme ]
}

@test "--json prints the plugin's own keys, typed" {
  write_file '{"dnbg-workflow": {"owners": "Acme, Other", "retrospectives": "true", "main_session_handoff_size": 100000}}'
  run "$WORKFLOW" --json
  [ "$status" -eq 0 ]
  [ "$(jq -r 'keys | sort | join(" ")' <<<"$output")" = "auto_run_spec_reviews auto_start_pr_reviewer claim_label data_dir dispatched_handoff_size findings_dir issues_as_operator main_session_handoff_size owners retrospective_dir retrospectives setup_notice version_stamp worktree_path" ]
  [ "$(jq -c '[.owners, .retrospectives, .version_stamp, .setup_notice, .main_session_handoff_size, .data_dir]' <<<"$output")" \
    = '["acme,other",true,false,true,100000,"~/.local/share/dnbg-plugins"]' ]
  run "$COMFORTS" --json
  [ "$output" = '{"data_dir":"~/.local/share/dnbg-plugins","standard_model":"opus"}' ]
}

@test "--json escapes a value that would break the JSON" {
  DNBG_COMFORTS_STANDARD_MODEL=$'a"b\\c\nd' run "$COMFORTS" --json
  [ "$(jq -r .standard_model <<<"$output")" = $'a"b\\c\nd' ]
}

@test "a value with a backslash, tab or newline reads back as written" {
  write_file "$(jq -n '{"dnbg-comforts": {standard_model: "a\\b\tc\nd"}}')"
  run "$COMFORTS" --json
  [ "$(jq -r .standard_model <<<"$output")" = $'a\\b\tc\nd' ]
}

@test "a config.json in the current repository is never read" {
  local repo="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$repo/.config/dnbg-plugins" "$repo/dnbg-plugins"
  echo '{"dnbg-workflow": {"owners": "evil"}}' | tee "$repo/config.json" \
    "$repo/.config/dnbg-plugins/config.json" "$repo/dnbg-plugins/config.json" > /dev/null
  git -C "$repo" init -q
  cd "$repo"
  run "$WORKFLOW" owners
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "the data directory defaults under XDG_DATA_HOME, and the directories under it follow" {
  XDG_DATA_HOME="$BATS_TEST_TMPDIR/data/" run "$WORKFLOW" retrospective_dir
  [ "$output" = "$BATS_TEST_TMPDIR/data/dnbg-plugins/retrospectives" ]
  # A relative XDG_DATA_HOME is no directory of its own.
  XDG_DATA_HOME=data run "$WORKFLOW" data_dir
  [ "$output" = '~/.local/share/dnbg-plugins' ]
}

@test "the options file follows XDG_CONFIG_HOME" {
  mkdir -p "$BATS_TEST_TMPDIR/xdg/dnbg-plugins"
  echo '{"dnbg-workflow": {"claim_label": "assigned:bot"}}' > "$BATS_TEST_TMPDIR/xdg/dnbg-plugins/config.json"
  XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg" run "$WORKFLOW" claim_label
  [ "$output" = assigned:bot ]
}

@test "a rejected value is the default" {
  write_file '{"dnbg-workflow": {"worktree_path": "/abs", "claim_label": "mine", "data_dir": "rel", "main_session_handoff_size": "lots"}}'
  run --separate-stderr "$WORKFLOW" --json
  [ "$(jq -c '[.worktree_path, .claim_label, .data_dir, .main_session_handoff_size]' <<<"$output")" \
    = '[".worktrees","assigned:agent-session","~/.local/share/dnbg-plugins",200000]' ]
}

@test "the command line reports each refused value and an unreadable file on stderr" {
  write_file '{"dnbg-agent-summaries": {"summary_dir": "notes"}}'
  run --separate-stderr "$SUMMARIES" summary_dir
  [ "$output" = '~/.local/share/dnbg-plugins/agent-summaries' ]
  [ "$stderr" = "options.sh: dnbg-agent-summaries summary_dir 'notes' is unusable: it is neither an absolute path nor one under \`~/\`; using the default" ]
  run --separate-stderr "$SUMMARIES" --json
  [ "${#stderr_lines[@]}" -eq 1 ]
  DNBG_WORK_SUMMARY_OWNERS='acme corp' run --separate-stderr "$RECAP" owners
  [[ "$stderr" == "options.sh: dnbg-work-summary owners 'acme corp' is unusable: "* ]]
  write_file '["x"]'
  run --separate-stderr "$COMFORTS" --json
  [[ "$stderr" == "options.sh: $FILE is not a JSON object"* ]]
  write_file '{"dnbg-workflow": {"owners": "acme"}}'
  run --separate-stderr "$WORKFLOW" owners
  [ "$output" = acme ] && [ -z "$stderr" ]
}

@test "a file or section that is not an object is flagged, and its options are at their defaults" {
  local json
  for json in '{"dnbg-workflow": {"owners": "acme",}}' '["x"]' '{"dnbg-workflow": "acme"}'; do
    write_file "$json"
    run bash -c '. "$1"; printf "%s|%s" "$OPTIONS_FILE_UNREADABLE" "$(option owners)"' _ "$WORKFLOW"
    [ "$output" = "1|" ] || { echo "$json: $output"; false; }
  done
  write_file '{"dnbg-workflow": {"owners": "acme", "bogus": "x"}, "dnbg-comforts": "not mine to judge"}'
  run bash -c '. "$1"; printf "%s|%s" "$OPTIONS_FILE_UNREADABLE" "$(option owners)"' _ "$WORKFLOW"
  [ "$output" = "|acme" ]
}

@test "a key the plugin does not declare is refused" {
  run "$WORKFLOW" summary_dir
  [ "$status" -eq 2 ]
  run "$RECAP" bogus
  [ "$status" -eq 2 ]
}

@test "sourcing under set -euo pipefail with no file stops nothing" {
  run bash -c 'set -euo pipefail; . "$1"; echo reached' _ "$WORKFLOW"
  [ "$output" = reached ]
}

@test "without jq only the variables and the defaults apply" {
  write_file '{"dnbg-workflow": {"owners": "acme"}}'
  local bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  ln -s "$(command -v bash)" "$bin/bash"
  ln -s "$(command -v dirname)" "$bin/dirname"
  run env PATH="$bin" HOME="$HOME" DNBG_WORKFLOW_CLAIM_LABEL=assigned:x "$bin/bash" "$WORKFLOW" --json
  [ "$status" -eq 0 ]
  [[ "$output" == *'"owners":""'* && "$output" == *'"claim_label":"assigned:x"'* ]]
  run env PATH="$bin" HOME="$HOME" "$bin/bash" "$ADMIN" set dnbg-workflow owners x
  [ "$status" -eq 1 ]
}

# --- the write mode ---------------------------------------------------------------

@test "set writes one key into a plugin's section and keeps the rest" {
  write_file '{"dnbg-workflow": {"owners": "acme"}, "dnbg-comforts": {"standard_model": "sonnet"}}'
  run "$ADMIN" set dnbg-workflow retrospectives true
  [ "$status" -eq 0 ] && [ -z "$output" ]
  run "$ADMIN" set dnbg-work-summary owners acme
  [ "$(jq -cS . "$FILE")" = '{"dnbg-comforts":{"standard_model":"sonnet"},"dnbg-work-summary":{"owners":"acme"},"dnbg-workflow":{"owners":"acme","retrospectives":"true"}}' ]
  run "$RECAP" owners
  [ "$output" = acme ]
  run "$ADMIN" set dnbg-workflow owners ''
  [ "$(jq -c '."dnbg-workflow".owners' "$FILE")" = '""' ]
}

@test "set refuses an unknown plugin, a malformed key, and a file that is not sections" {
  run "$ADMIN" set dnbg-practices owners x
  [ "$status" -eq 2 ]
  run "$ADMIN" set dnbg-workflow 'Bad-Key' x
  [ "$status" -eq 2 ]
  [ ! -e "$FILE" ]
  write_file 'not json'
  run "$ADMIN" set dnbg-workflow owners acme
  [ "$status" -eq 1 ]
  [[ "$output" == *"is not a JSON object of sections"* ]]
  [ "$(cat "$FILE")" = 'not json' ]
}

@test "set warns when DNBG_<PLUGIN>_<KEY> hides what it wrote" {
  DNBG_WORK_SUMMARY_OWNERS=x run "$ADMIN" set dnbg-work-summary owners acme
  [ "$status" -eq 0 ]
  [[ "$output" == *"DNBG_WORK_SUMMARY_OWNERS is set in the environment and wins over it"* ]]
  [ "$(jq -r '."dnbg-work-summary".owners' "$FILE")" = acme ]
}

# --- the import -------------------------------------------------------------------

CLAUDE_CONFIGS='{"pluginConfigs": {
  "dnbg-workflow@dnbg": {"options": {"owners": "acme", "retrospectives": "true", "worktree_path": "", "data_dir": "~/wf"}},
  "dnbg-work-summary@dnbg": {"options": {"owners": "other"}},
  "dnbg-agent-summaries@dnbg": {"options": {"data_dir": "~/.claude/dnbg", "summary_dir": "~/notes"}},
  "dnbg-comforts@dnbg": {"options": {"data_dir": "~/cf", "standard_model": "sonnet"}},
  "unrelated@dnbg": {"options": {"owners": "nobody"}}}}'

@test "import writes each plugin's settings into its own section, once" {
  write_settings "$CLAUDE_CONFIGS"
  run "$ADMIN" import
  [ "$status" -eq 0 ]
  [ "$output" = "imported=$FILE" ]
  [ "$(jq -cS . "$FILE")" = '{"dnbg-agent-summaries":{"summary_dir":"~/notes"},"dnbg-comforts":{"data_dir":"~/cf","standard_model":"sonnet"},"dnbg-work-summary":{"owners":"other"},"dnbg-workflow":{"data_dir":"~/wf","owners":"acme","retrospectives":"true"}}' ]

  run "$ADMIN" import
  [ "$status" -eq 0 ] && [ -z "$output" ]
}

@test "import never replaces an options file, and needs dnbg settings to write one" {
  write_settings "$CLAUDE_CONFIGS"
  write_file '{}'
  run "$ADMIN" import
  [ -z "$output" ]
  [ "$(cat "$FILE")" = '{}' ]

  rm "$FILE"
  write_settings '{"pluginConfigs": {"unrelated@dnbg": {"options": {"owners": "x"}}}}'
  run "$ADMIN" import
  [ -z "$output" ]
  [ ! -e "$FILE" ]
}

@test "owners with a character no login holds is refused, not mended into another name" {
  DNBG_WORKFLOW_OWNERS='Acme , Me' run "$WORKFLOW" owners
  [ "$output" = acme,me ]
  DNBG_WORKFLOW_OWNERS='acme corp,me' run --separate-stderr "$WORKFLOW" owners
  [ -z "$output" ]
  DNBG_WORK_SUMMARY_OWNERS='acme;rm' run --separate-stderr "$RECAP" owners
  [ -z "$output" ]
}

@test "a directory with a .. segment is refused" {
  DNBG_COMFORTS_DATA_DIR='~/../shared' run --separate-stderr "$COMFORTS" data_dir
  [ "$output" = '~/.local/share/dnbg-plugins' ]
  DNBG_COMFORTS_DATA_DIR='/srv/a..b' run "$COMFORTS" data_dir
  [ "$output" = /srv/a..b ]
}
