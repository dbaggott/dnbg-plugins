#!/usr/bin/env bats
#
# Tests for the setup state check. Each runs a copy of the scripts beside its own
# roles/ (role-tree.bash), on a PATH holding only what the test links into it, so
# a tool is absent by being left out. `gh` and `claude` are stubs.

load role-tree

setup() {
  make_role_tree
  add_role author operator
  CHECK="$TREE/scripts/setup-check.sh"
  mkdir -p "$TREE/.claude-plugin"
  echo '{"name":"dnbg-workflow"}' > "$TREE/.claude-plugin/plugin.json"

  export CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/claude"
  unset DISABLE_AUTOUPDATER FORCE_AUTOUPDATE_PLUGINS AI_AGENT XDG_DATA_HOME
  mkdir -p "$CLAUDE_CONFIG_DIR/plugins"
  BIN="$BATS_TEST_TMPDIR/path"; mkdir -p "$BIN"
  # What the scripts themselves run, then the six tools the check looks for.
  link bash env dirname grep tr awk
  link jq git python3 openssl curl
  export GH_LOGIN="$BATS_TEST_TMPDIR/gh-login"; : > "$GH_LOGIN"
  cat > "$BIN/gh" <<'STUB'
#!/usr/bin/env bash
[ "$1 $2" = "auth token" ] && [ -f "$GH_LOGIN" ] && { echo gho_stub; exit 0; }
exit 1
STUB
  chmod +x "$BIN/gh"
  claude_version "2.1.311 (Claude Code)"
}

link() {  # <bin>...
  local bin
  for bin in "$@"; do ln -sf "$(command -v "$bin")" "$BIN/$bin"; done
}

claude_version() {  # <what `claude --version` prints>
  printf '#!/usr/bin/env bash\necho "%s"\n' "$1" > "$BIN/claude"
  chmod +x "$BIN/claude"
}

# Each id is recorded as installed somewhere else, except one given as
# `<id>=here`, which is recorded at the tree the check runs from.
record_installs() {  # <plugin@marketplace>[=here]...
  printf '%s\n' "$@" | jq -R --arg here "$TREE" '
      (endswith("=here")) as $h | (sub("=here$"; "")) as $id
      | {($id): [{scope: "user", installPath: (if $h then $here else "/elsewhere/" + $id end)}]}' \
    | jq -s '{version: 2, plugins: add}' > "$CLAUDE_CONFIG_DIR/plugins/installed_plugins.json"
}

# Every case ends on exactly one result line, whatever else it asserts.
# Leading NAME=value arguments are the environment, such as an option's
# DNBG_WORKFLOW_<KEY>; the rest go to the script.
check() {
  local env=()
  while [[ "${1:-}" =~ ^[A-Z_]+= ]]; do env+=("$1"); shift; done
  run env PATH="$BIN" ${env[@]+"${env[@]}"} "$CHECK" "$@"
  [ "$status" -eq 0 ]
  [ "$(grep -c '^result=' <<<"$output")" -eq 1 ] || { echo "$output"; false; }
  [[ "${lines[${#lines[@]}-1]}" == result=* ]] || { echo "$output"; false; }
}

# Claude's update instruction, which ends a `below` client line.
UPDATE="Run \`claude update\` in a terminal, which names the package manager's command on an install it does not update itself."

has_line() { grep -qxF -- "$1" <<<"$output" || { echo "no line: $1"; echo "$output"; false; }; }

@test "a fresh install reads every check, and is open on owners and roles" {
  check
  has_line "check=tools state=ok missing=none"
  has_line "check=gh-auth state=ok"
  has_line "check=client state=ok harness=claude version=2.1.311 floor=2.1.207"
  has_line "check=owners state=empty"
  has_line "check=roles state=unconfigured configured=none fallback=author unconfigured=reviewer"
  has_line "check=retrospectives state=off"
  has_line "check=version-stamp state=off"
  has_line "check=auto-run-spec-reviews state=off"
  has_line "check=setup-notice state=on"
  has_line "check=main-session-handoff-size value=200000"
  has_line "check=dispatched-handoff-size value=150000"
  has_line "check=plugins state=unknown self=none installed=none"
  has_line "check=auto-update state=unknown"
  has_line "result=OK setup=incomplete open=owners,roles"
  has_line "check=auto-start-pr-reviewer state=off"
  has_line "check=merge-performer state=missing record=$XDG_CONFIG_HOME/dnbg-inbox/config.json"
  [ "${#lines[@]}" -eq 16 ]
}

@test "owners set, the reviewer configured and the tools present is complete, whatever the optional settings" {
  export DNBG_REVIEWER_APP_ID=42
  check DNBG_WORKFLOW_OWNERS='acme-corp, yourname'
  has_line "check=owners state=set value=acme-corp,yourname"
  has_line "check=roles state=ok configured=reviewer fallback=author unconfigured=none"
  has_line "result=OK setup=complete open=none"
  check DNBG_WORKFLOW_OWNERS=acme DNBG_WORKFLOW_RETROSPECTIVES=true DNBG_WORKFLOW_VERSION_STAMP=true DNBG_WORKFLOW_AUTO_RUN_SPEC_REVIEWS=true
  has_line "result=OK setup=complete open=none"
}

@test "owners is empty as an empty value, an unset one, or separators alone" {
  local arg
  for arg in 'DNBG_WORKFLOW_OWNERS=' 'DNBG_WORKFLOW_OWNERS= , ,' 'DNBG_WORKFLOW_RETROSPECTIVES=true'; do
    check "$arg"
    has_line "check=owners state=empty"
  done
}

@test "an optional setting is on for the affirmative alone" {
  check DNBG_WORKFLOW_RETROSPECTIVES=true DNBG_WORKFLOW_VERSION_STAMP=TRUE DNBG_WORKFLOW_AUTO_RUN_SPEC_REVIEWS=True DNBG_WORKFLOW_AUTO_START_PR_REVIEWER=true
  has_line "check=auto-start-pr-reviewer state=on"
  has_line "check=retrospectives state=on"
  has_line "check=version-stamp state=on"
  has_line "check=auto-run-spec-reviews state=on"
  local v
  for v in false yes ''; do
    check DNBG_WORKFLOW_RETROSPECTIVES="$v" DNBG_WORKFLOW_VERSION_STAMP="$v" DNBG_WORKFLOW_AUTO_RUN_SPEC_REVIEWS="$v" DNBG_WORKFLOW_AUTO_START_PR_REVIEWER="$v"
    has_line "check=auto-start-pr-reviewer state=off"
    has_line "check=retrospectives state=off"
    has_line "check=version-stamp state=off"
    has_line "check=auto-run-spec-reviews state=off"
  done
}

@test "a handoff size reports the value in force, the default for anything unparseable" {
  check DNBG_WORKFLOW_MAIN_SESSION_HANDOFF_SIZE=100000 DNBG_WORKFLOW_DISPATCHED_HANDOFF_SIZE=0140000
  has_line "check=main-session-handoff-size value=100000"
  has_line "check=dispatched-handoff-size value=140000"
  local v
  for v in '' 200K 0 -1 1.5; do
    check DNBG_WORKFLOW_MAIN_SESSION_HANDOFF_SIZE="$v" DNBG_WORKFLOW_DISPATCHED_HANDOFF_SIZE="$v"
    has_line "check=main-session-handoff-size value=200000"
    has_line "check=dispatched-handoff-size value=150000"
  done
}

@test "a missing tool is named and opens the check" {
  rm "$BIN/python3" "$BIN/curl"
  check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=tools state=missing missing=python3,curl"
  has_line "result=OK setup=incomplete open=tools,roles"
}

@test "without jq, roles and plugins are unknown rather than open" {
  rm "$BIN/jq"
  record_installs dnbg-workflow@dnbg
  check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=tools state=missing missing=jq"
  has_line "check=roles state=unknown configured=none fallback=none unconfigured=none"
  has_line "check=plugins state=unknown self=none installed=none"
  has_line "result=OK setup=incomplete open=tools"
}

@test "gh with no stored login opens gh-auth, and no gh leaves it unknown" {
  rm "$GH_LOGIN"
  check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=gh-auth state=none"
  has_line "result=OK setup=incomplete open=gh-auth,roles"
  rm "$BIN/gh"
  check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=gh-auth state=unknown"
  has_line "result=OK setup=incomplete open=tools,roles"
}

@test "gh-auth reads the stored login, not a token in the environment" {
  rm "$GH_LOGIN"
  cat > "$BIN/gh" <<'STUB'
#!/usr/bin/env bash
[ -n "${GH_TOKEN:-}${GITHUB_TOKEN:-}" ] && exit 0
exit 1
STUB
  GH_TOKEN=ghs_x GITHUB_TOKEN=ghs_y check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=gh-auth state=none"
}

@test "the client version is compared with the floor field by field" {
  export DNBG_REVIEWER_APP_ID=42
  claude_version "2.1.206 (Claude Code)"
  check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=below harness=claude version=2.1.206 floor=2.1.207 update=$UPDATE"
  has_line "result=OK setup=incomplete open=client"
  local v
  for v in 2.1.207 2.10.0 3.0.0; do
    claude_version "$v (Claude Code)"
    check DNBG_WORKFLOW_OWNERS=acme
    has_line "check=client state=ok harness=claude version=$v floor=2.1.207"
  done
  claude_version "1.9.999"
  check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=below harness=claude version=1.9.999 floor=2.1.207 update=$UPDATE"
}

@test "the running client's own version wins over a claude on PATH" {
  export DNBG_REVIEWER_APP_ID=42
  claude_version "2.1.311 (Claude Code)"
  AI_AGENT=claude-code_2-1-197_harness check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=below harness=claude version=2.1.197 floor=2.1.207 update=$UPDATE"
  AI_AGENT=claude-code_2-10-0_agent check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=ok harness=claude version=2.10.0 floor=2.1.207"
  # Another tool's agent name says nothing about the client.
  AI_AGENT=cursor_1-2-3_agent check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=ok harness=claude version=2.1.311 floor=2.1.207"
}

@test "dnbg-comforts installed raises the floor to its own" {
  export DNBG_REVIEWER_APP_ID=42
  record_installs dnbg-workflow@dnbg=here dnbg-comforts@dnbg
  claude_version "2.1.298 (Claude Code)"
  check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=below harness=claude version=2.1.298 floor=2.1.299 update=$UPDATE"
  has_line "result=OK setup=incomplete open=client"
  claude_version "2.1.299 (Claude Code)"
  check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=ok harness=claude version=2.1.299 floor=2.1.299"
  record_installs dnbg-workflow@dnbg=here
  claude_version "2.1.298 (Claude Code)"
  check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=ok harness=claude version=2.1.298 floor=2.1.207"
  # Installed only for another project: it never loads here.
  jq '.plugins["dnbg-comforts@dnbg"] = [{scope: "project", projectPath: "/elsewhere", installPath: "/x"}]' \
    "$CLAUDE_CONFIG_DIR/plugins/installed_plugins.json" > "$BATS_TEST_TMPDIR/record"
  mv "$BATS_TEST_TMPDIR/record" "$CLAUDE_CONFIG_DIR/plugins/installed_plugins.json"
  CLAUDE_PROJECT_DIR=/here check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=ok harness=claude version=2.1.298 floor=2.1.207"
  CLAUDE_PROJECT_DIR=/elsewhere check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=below harness=claude version=2.1.298 floor=2.1.299 update=$UPDATE"
}

@test "a client version that cannot be read is unknown, and not open" {
  export DNBG_REVIEWER_APP_ID=42
  claude_version "Claude Code, some build"
  check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=unknown harness=claude version=unknown floor=2.1.207"
  has_line "result=OK setup=complete open=none"
  rm "$BIN/claude"
  check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=unknown harness=claude version=unknown floor=2.1.207"
}

@test "a resolver refusal opens roles with its reason" {
  export DNBG_REVIEWER_APP_ID=42 DNBG_AUTHOR_APP_ID=42
  check DNBG_WORKFLOW_OWNERS=acme
  has_line "check=roles state=error configured=none fallback=none unconfigured=none reason=shared-identity"
  has_line "result=OK setup=incomplete open=roles"
}

@test "plugins names the install the check runs from, and the siblings recorded beside it" {
  record_installs other@elsewhere dnbg-workflow@old dnbg-workflow@dnbg=here \
    dnbg-agent-summaries@dnbg dnbg-practices@dnbg
  check
  has_line "check=plugins state=ok self=dnbg-workflow@dnbg installed=dnbg-practices,dnbg-agent-summaries"
  # Installed, but this copy is not that install: a --plugin-dir load.
  record_installs dnbg-workflow@dnbg
  check
  has_line "check=plugins state=ok self=none installed=none"
  record_installs other@elsewhere
  check
  has_line "check=plugins state=ok self=none installed=none"
  echo 'not json' > "$CLAUDE_CONFIG_DIR/plugins/installed_plugins.json"
  check
  has_line "check=plugins state=unknown self=none installed=none"
}

@test "the setup notice is off for the negative alone" {
  check DNBG_WORKFLOW_SETUP_NOTICE=FALSE
  has_line "check=setup-notice state=off"
  local v
  for v in true no ''; do
    check DNBG_WORKFLOW_SETUP_NOTICE="$v"
    has_line "check=setup-notice state=on"
  done
}

@test "plugin-options reads each installed plugin's own copy, and is unknown for one it cannot run" {
  jq -n --arg r "$BATS_TEST_DIRNAME/.." '{version: 2, plugins: {
      "dnbg-agent-summaries@dnbg": [{scope: "user", installPath: ($r + "/dnbg-agent-summaries")}],
      "dnbg-work-summary@dnbg": [{scope: "project", installPath: "/gone"},
                                 {scope: "user", installPath: ($r + "/dnbg-work-summary")}],
      "dnbg-comforts@dnbg": [{scope: "user", installPath: "/a-release-before-the-options-file"}]}}' \
    > "$CLAUDE_CONFIG_DIR/plugins/installed_plugins.json"
  check DNBG_AGENT_SUMMARIES_SUMMARY_DIR=/srv/notes DNBG_WORKFLOW_OWNERS=acme
  has_line 'check=plugin-options plugin=dnbg-agent-summaries state=ok values={"data_dir":"~/.local/share/dnbg-plugins","summary_dir":"/srv/notes"}'
  has_line 'check=plugin-options plugin=dnbg-work-summary state=ok values={"owners":""}'
  has_line "check=plugin-options plugin=dnbg-comforts state=unknown"
  record_installs dnbg-practices@dnbg
  check
  ! grep -q '^check=plugin-options' <<<"$output"
}

# The two files the auto-update setting is written to, each given as its JSON,
# or `-` for no file.
marketplaces() {  # <known_marketplaces.json> <settings.json>
  rm -f "$CLAUDE_CONFIG_DIR/plugins/known_marketplaces.json" "$CLAUDE_CONFIG_DIR/settings.json"
  [ "$1" = - ] || printf '%s\n' "$1" > "$CLAUDE_CONFIG_DIR/plugins/known_marketplaces.json"
  [ "$2" = - ] || printf '%s\n' "$2" > "$CLAUDE_CONFIG_DIR/settings.json"
}

SOURCE='"source": {"source": "github", "repo": "dbaggott/dnbg-plugins"}'

@test "auto-update is on when either file's entry for the marketplace has it on" {
  record_installs dnbg-workflow@dnbg=here
  marketplaces "{\"dnbg\": {$SOURCE, \"autoUpdate\": true}}" '{}'
  check
  has_line "check=auto-update state=on marketplace=dnbg"
  marketplaces '{"other": {"autoUpdate": false}}' "{\"extraKnownMarketplaces\": {\"dnbg\": {$SOURCE, \"autoUpdate\": true}}}"
  check
  has_line "check=auto-update state=on marketplace=dnbg"
  marketplaces - "{\"extraKnownMarketplaces\": {\"dnbg\": {$SOURCE, \"autoUpdate\": true}}}"
  check
  has_line "check=auto-update state=on marketplace=dnbg"
  marketplaces "{\"dnbg\": {\"autoUpdate\": false}}" "{\"extraKnownMarketplaces\": {\"dnbg\": {\"autoUpdate\": true}}}"
  check
  has_line "check=auto-update state=on marketplace=dnbg"
}

@test "auto-update is off when an entry exists and none has it on" {
  record_installs dnbg-workflow@dnbg=here
  marketplaces "{\"dnbg\": {$SOURCE}}" -
  check
  has_line "check=auto-update state=off marketplace=dnbg"
  marketplaces - "{\"extraKnownMarketplaces\": {\"dnbg\": {$SOURCE, \"autoUpdate\": false}}}"
  check
  has_line "check=auto-update state=off marketplace=dnbg"
  marketplaces "{\"dnbg\": {\"autoUpdate\": \"true\"}}" "{\"extraKnownMarketplaces\": {\"dnbg\": {\"autoUpdate\": false}}}"
  check
  has_line "check=auto-update state=off marketplace=dnbg"
}

@test "DISABLE_AUTOUPDATER turns auto-update off, unless FORCE_AUTOUPDATE_PLUGINS=1 keeps plugin updates" {
  record_installs dnbg-workflow@dnbg=here
  marketplaces "{\"dnbg\": {\"autoUpdate\": true}}" "{\"extraKnownMarketplaces\": {\"dnbg\": {\"autoUpdate\": true}}}"
  DISABLE_AUTOUPDATER=1 check
  has_line "check=auto-update state=off marketplace=dnbg"
  DISABLE_AUTOUPDATER=1 FORCE_AUTOUPDATE_PLUGINS=0 check
  has_line "check=auto-update state=off marketplace=dnbg"
  DISABLE_AUTOUPDATER=1 FORCE_AUTOUPDATE_PLUGINS=1 check
  has_line "check=auto-update state=on marketplace=dnbg"
  DISABLE_AUTOUPDATER= check
  has_line "check=auto-update state=on marketplace=dnbg"
}

@test "auto-update is unknown when neither file has an entry for the marketplace" {
  record_installs dnbg-workflow@dnbg=here
  marketplaces - -
  check
  has_line "check=auto-update state=unknown marketplace=dnbg"
  marketplaces '{"other": {"autoUpdate": true}}' '{"extraKnownMarketplaces": {"other": {"autoUpdate": true}}}'
  check
  has_line "check=auto-update state=unknown marketplace=dnbg"
  marketplaces 'not json' '["dnbg"]'
  check
  has_line "check=auto-update state=unknown marketplace=dnbg"
  DISABLE_AUTOUPDATER=1 check
  has_line "check=auto-update state=unknown marketplace=dnbg"
}

@test "auto-update reads the marketplace the check's own install came from" {
  record_installs dnbg-workflow@dnbg dnbg-workflow@mine=here
  marketplaces '{"dnbg": {"autoUpdate": true}, "mine": {"autoUpdate": false}}' -
  check
  has_line "check=plugins state=ok self=dnbg-workflow@mine installed=none"
  has_line "check=auto-update state=off marketplace=mine"
}

@test "auto-update is unknown without jq, and for a copy that is no recorded install" {
  marketplaces '{"dnbg": {"autoUpdate": true}}' '{"extraKnownMarketplaces": {"dnbg": {"autoUpdate": true}}}'
  record_installs dnbg-workflow@dnbg
  check
  has_line "check=plugins state=ok self=none installed=none"
  has_line "check=auto-update state=unknown"
  record_installs dnbg-workflow@dnbg=here
  rm "$BIN/jq"
  check
  has_line "check=auto-update state=unknown"
}

@test "an argument it does not know is bad-args, and nothing else is printed" {
  check --owner=acme
  [ "$output" = "result=ERROR reason=bad-args" ]
  check acme
  [ "$output" = "result=ERROR reason=bad-args" ]
}

@test "a harness with no entry file has an unknown client, and it is not open" {
  export DNBG_REVIEWER_APP_ID=42
  check DNBG_HARNESS=no-entry-file DNBG_WORKFLOW_OWNERS=acme
  has_line "check=client state=unknown harness=no-entry-file version=unknown floor=unknown"
  has_line "result=OK setup=complete open=none"
}

@test "setup's record of the merge performer: written, rewritten on a re-run, keeping other keys" {
  RECORD="$XDG_CONFIG_HOME/dnbg-inbox/config.json"
  check
  has_line "check=merge-performer state=missing record=$RECORD"
  run "$TREE/scripts/record-merge-performer.sh"
  [ "$output" = "result=OK record=$RECORD performer=$TREE/scripts" ]
  check
  has_line "check=merge-performer state=ok record=$RECORD performer=$TREE/scripts"

  # A record left by an older version, beside a key of someone else's.
  echo '{"other": 1, "performer": "/gone/2026.1.1/scripts"}' > "$RECORD"
  check
  has_line "check=merge-performer state=broken record=$RECORD performer=/gone/2026.1.1/scripts"
  run "$TREE/scripts/record-merge-performer.sh"
  [ "$status" -eq 0 ] && [[ "$output" == result=OK* ]]
  [ "$(jq -c . "$RECORD")" = "{\"other\":1,\"performer\":\"$TREE/scripts\"}" ]
  check
  has_line "check=merge-performer state=ok record=$RECORD performer=$TREE/scripts"
}

@test "a record that is no JSON object, or names a directory without both scripts, is broken and never open" {
  RECORD="$XDG_CONFIG_HOME/dnbg-inbox/config.json"
  mkdir -p "$(dirname "$RECORD")"
  echo 'not json' > "$RECORD"
  check DNBG_WORKFLOW_OWNERS=acme DNBG_REVIEWER_APP_ID=42
  has_line "check=merge-performer state=broken record=$RECORD"
  [[ "${lines[${#lines[@]}-1]}" != *merge-performer* ]]

  half="$BATS_TEST_TMPDIR/half"; mkdir -p "$half"
  cp "$TREE/scripts/merge-pr.sh" "$half/"
  jq -n --arg d "$half" '{performer: $d}' > "$RECORD"
  check
  has_line "check=merge-performer state=broken record=$RECORD performer=$half"
  cp "$TREE/scripts/merge-command.sh" "$half/"; chmod -x "$half/merge-command.sh"
  check
  has_line "check=merge-performer state=broken record=$RECORD performer=$half"

  echo '{"other": 1}' > "$RECORD"
  check
  has_line "check=merge-performer state=missing record=$RECORD"
  echo '{"performer": false}' > "$RECORD"
  check
  has_line "check=merge-performer state=broken record=$RECORD"

  # The record script replaces a file that is no JSON object.
  echo 'not json' > "$RECORD"
  run "$TREE/scripts/record-merge-performer.sh"
  [[ "$output" == result=OK* ]]
  check
  has_line "check=merge-performer state=ok record=$RECORD performer=$TREE/scripts"
}

@test "the record script writes through a symlink, keeping the file's mode" {
  RECORD="$XDG_CONFIG_HOME/dnbg-inbox/config.json"
  target="$BATS_TEST_TMPDIR/dotfiles/config.json"
  mkdir -p "$(dirname "$RECORD")" "$(dirname "$target")"
  echo '{"other": 1}' > "$target"; chmod 644 "$target"
  ln -s "$target" "$RECORD"
  run "$TREE/scripts/record-merge-performer.sh"
  [[ "$output" == result=OK* ]]
  [ -L "$RECORD" ]
  [ "$(jq -c . "$target")" = "{\"other\":1,\"performer\":\"$TREE/scripts\"}" ]
  [ "$(stat -c %a "$target" 2>/dev/null || stat -f %Lp "$target")" = 644 ]
}

@test "the merge-performer check is unknown without jq, and the record script refuses" {
  rm "$BIN/jq"
  check
  has_line "check=merge-performer state=unknown record=$XDG_CONFIG_HOME/dnbg-inbox/config.json"
  run env PATH="$BIN" "$TREE/scripts/record-merge-performer.sh"
  [ "$output" = "result=ERROR reason=no-jq record=$XDG_CONFIG_HOME/dnbg-inbox/config.json" ]
}
