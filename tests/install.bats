#!/usr/bin/env bats
#
# scripts/install.sh against stub harnesses, which log their calls and keep
# what is "installed" in files, and a local repo standing in for GitHub.

bats_require_minimum_version 1.5.0

INSTALL="${BATS_TEST_DIRNAME}/../scripts/install.sh"

setup() {
  TMP="$(mktemp -d)"
  export STATE="$TMP/state" CALLS="$TMP/calls" HOME="$TMP/home"
  export XDG_CACHE_HOME="$TMP/cache" XDG_CONFIG_HOME="$TMP/config"
  mkdir -p "$STATE" "$HOME" "$TMP/bin"
  : >"$CALLS"

  SRC="$TMP/src"
  mkdir -p "$SRC/.agents/plugins"
  local p
  for p in dnbg-workflow dnbg-practices; do
    mkdir -p "$SRC/$p/.claude-plugin"
    echo "{\"name\":\"$p\",\"version\":\"2.0.0\"}" | tee "$SRC/$p/plugin.json" >"$SRC/$p/.claude-plugin/plugin.json"
  done
  echo '{"plugins":[{"name":"dnbg-workflow"},{"name":"dnbg-practices"}]}' >"$SRC/.agents/plugins/marketplace.json"
  git -C "$SRC" init -q
  commit_src
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.file://$SRC.insteadOf"
  export GIT_CONFIG_VALUE_0="https://github.com/dbaggott/dnbg-plugins.git"

  # The installer runs with only these and the stubs, so no real harness is found.
  for p in bash git jq mktemp rm sleep basename cat grep env sort; do
    ln -s "$(command -v "$p")" "$TMP/bin/$p"
  done
}

install() { PATH="$TMP/bin" "$INSTALL" "$@"; }

teardown() { rm -rf "$TMP"; }

commit_src() {
  git -C "$SRC" add -A
  git -C "$SRC" -c user.name=t -c user.email=t@t commit -qm "$RANDOM"
}

# A stub harness named <name>, running stdin after logging its call.
stub() {  # <name>
  { echo '#!/usr/bin/env bash'; echo "echo \"$1 \$*\" >>\"\$CALLS\""; cat; } >"$TMP/bin/$1"
  chmod +x "$TMP/bin/$1"
}

# agy, with its plugins in $STATE/agy as `<name> <version>` lines; an install
# gives $AGY_GIVES, by default the latest version.
stub_agy() {
  stub agy <<'SH'
case "$1 $2" in
  "plugin list") jq -R -s 'split("\n") | map(select(. != "") | split(" ") | {name: .[0], version: .[1]})' "$STATE/agy" ;;
  "plugin install")
    p=${3##*/}
    kept=$(while read -r n v; do [ "$n" = "$p" ] || echo "$n $v"; done <"$STATE/agy")
    printf '%s\n' "$kept" "$p ${AGY_GIVES:-2.0.0}" >"$STATE/agy" ;;
esac
SH
  : >"$STATE/agy"
}

# codex, with its marketplace source in $STATE/source and its plugins in
# $STATE/codex/<name>, holding a version; $TRUST is what the trust script prints.
stub_codex() {
  mkdir -p "$STATE/codex" "$STATE/wf/scripts"
  printf '#!/usr/bin/env bash\necho "%s"\n' "${TRUST:-result=OK trusted=8}" >"$STATE/wf/scripts/codex-config.sh"
  chmod +x "$STATE/wf/scripts/codex-config.sh"
  stub codex <<'SH'
case "$2 $3" in
  "marketplace list")
    if [ -f "$STATE/source" ]; then
      jq -n --arg s "$(cat "$STATE/source")" '{marketplaces: [{name: "dnbg", marketplaceSource: {source: $s}}]}'
    else echo '{"marketplaces":[]}'; fi ;;
  "marketplace add") echo "https://github.com/$4.git" >"$STATE/source" ;;
  "marketplace remove") rm "$STATE/source" ;;
  "marketplace upgrade") ;;
  "list "*)
    for f in "$STATE"/codex/*; do
      [ -f "$f" ] && jq -n --arg n "${f##*/}" --arg v "$(cat "$f")" '($v | split(" ")) as $w | {name: $n, version: $w[0], enabled: ($w[1] != "off")}'
    done | jq -s '{installed: .}' ;;
  "add "*) echo 2.0.0 >"$STATE/codex/${3%@dnbg}"; jq -n --arg p "$STATE/wf" '{installedPath: $p}' ;;
esac
SH
}

# claude, with its marketplace source in $STATE/csource and plugins in
# $STATE/claude/<name>.
stub_claude() {
  mkdir -p "$STATE/claude"
  stub claude <<'SH'
case "$2 $3" in
  "marketplace list")
    if [ -f "$STATE/csource" ]; then jq -n --arg r "$(cat "$STATE/csource")" '[{name: "dnbg", repo: $r}]'
    else echo '[]'; fi ;;
  "marketplace add") echo "$4" >"$STATE/csource" ;;
  "marketplace update") ;;
  "list "*)
    for f in "$STATE"/claude/*; do
      [ -f "$f" ] && jq -n --arg n "${f##*/}@dnbg" --arg v "$(cat "$f")" '{id: $n, version: $v, scope: "user"}'
    done | jq -s --argjson more "${CLAUDE_MORE:-[]}" '. + $more + [{id: "other@elsewhere", version: "9", scope: "user"}]' ;;
  "install "*) echo 2.0.0 >"$STATE/claude/dnbg-workflow"; echo 2.0.0 >"$STATE/claude/dnbg-practices" ;;
  "update "*) echo 2.0.0 >"$STATE/claude/${3%@dnbg}" ;;
esac
SH
}

# opencode, which lists the plugin from the third query on, and whose `update`
# fails before that.
stub_opencode() {
  stub opencode <<'SH'
n=$(cat "$STATE/queries" 2>/dev/null || echo 0)
case "$2" in
  list) echo $((n + 1)) >"$STATE/queries"; [ "$n" -lt 2 ] && echo "No plugins found" || echo "dnbg abc github:dbaggott/dnbg-plugins#main" ;;
  update) [ "$n" -ge 3 ] || { echo "Error: Plugin is not configured"; exit 1; } ;;
esac
SH
  local fetched v
  for fetched in 999:1.0.0 1000:"${1:-2.0.0}"; do
    v="$XDG_CACHE_HOME/opencode/npm/git-dnbg-plugins-abc/${fetched%%:*}/node_modules/dnbg-plugins/dnbg-workflow/.claude-plugin"
    mkdir -p "$v"
    echo "{\"name\":\"dnbg-workflow\",\"version\":\"${fetched#*:}\"}" >"$v/plugin.json"
  done
}

@test "a machine with no harness fails, naming each one skipped" {
  run -1 install
  [ "$(grep -c 'not installed, skipped' <<<"$output")" = 4 ]
  [[ "$output" == *"No supported harness found."* ]]
}

@test "an unknown harness is refused before anything runs" {
  stub_agy
  run -1 install agy cursor
  [[ "$output" == *"unknown harness 'cursor'"* ]]
  [ ! -s "$CALLS" ]
}

@test "only the harnesses named are touched" {
  stub_agy; stub_codex
  run -0 install agy
  ! grep -q '^codex' "$CALLS"
}

@test "it runs when piped into bash" {
  stub_agy
  PATH="$TMP/bin" run -0 bash -c 'bash -s -- agy <"$0"' "$INSTALL"
  [[ "$output" == *"ok     dnbg-practices 2.0.0"* ]]
  [[ "$output" == *"ok     dnbg-workflow 2.0.0"* ]]
}

@test "agy: a partial install is updated and gains no plugin" {
  stub_agy
  echo "dnbg-practices 1.0.0" >"$STATE/agy"
  run -0 install agy
  [[ "$output" == *"ok     dnbg-practices 2.0.0"* ]]
  [[ "$output" == *"dnbg-workflow is not installed; to add it: "* ]]
  ! grep -qE '(install|add) .*dnbg-workflow' "$CALLS"
}

@test "a harness that reports success but stays behind fails as stale" {
  stub_agy
  AGY_GIVES=1.0.0 run -1 install agy
  [[ "$output" == *"STALE  dnbg-workflow 1.0.0, latest is 2.0.0"* ]]
  [[ "$output" == *"FAILED: agy"* ]]
}

@test "the run ends by listing only the versions that changed, across harnesses" {
  stub_agy; stub_codex
  printf '%s\n' "dnbg-workflow 1.0.0" "dnbg-practices 2.0.0" >"$STATE/agy"
  echo 1.5.0 >"$STATE/codex/dnbg-practices"
  run -0 install agy codex
  [[ "$output" == *"
Changed:
  agy       dnbg-workflow 1.0.0 -> 2.0.0
  codex     dnbg-practices 1.5.0 -> 2.0.0
Restart running sessions of these to pick it up.

All on the latest release." ]]
}

@test "a run that changes nothing says so" {
  stub_agy
  printf '%s\n' "dnbg-workflow 2.0.0" "dnbg-practices 2.0.0" >"$STATE/agy"
  run -0 install agy
  [[ "$output" == *"No plugin version changed."* ]]
  [[ "$output" != *"Restart running"* && "$output" != *"Changed:"* ]]
}

@test "a first install is listed as new" {
  stub_opencode
  mv "$XDG_CACHE_HOME" "$TMP/fetched"
  { head -2 "$TMP/bin/opencode"
    echo "[ \"\$2\" = add ] && \"$(command -v cp)\" -R \"$TMP/fetched\" \"\$XDG_CACHE_HOME\""
    tail -n +3 "$TMP/bin/opencode"
  } >"$TMP/opencode"
  cat "$TMP/opencode" >"$TMP/bin/opencode"
  run -0 install opencode
  [[ "$output" == *"  opencode  dnbg-workflow 2.0.0, newly installed"* ]]
}

@test "changes made before a harness failed are still listed" {
  stub_agy; stub_codex
  echo "dnbg-workflow 0.5.0" >"$STATE/agy"; echo 1.0.0 >"$STATE/codex/dnbg-practices"
  AGY_GIVES=1.0.0 run -1 install agy codex
  [[ "$output" == *"  agy       dnbg-workflow 0.5.0 -> 1.0.0"* ]]
  [[ "$output" == *"  codex     dnbg-practices 1.0.0 -> 2.0.0"* ]]
  [[ "$output" == *"FAILED: agy" ]]
}

@test "a plugin lost during the update is listed" {
  stub_agy
  printf '%s\n' "dnbg-workflow 1.0.0" "dnbg-practices 2.0.0" >"$STATE/agy"
  { head -2 "$TMP/bin/agy"
    echo '[ "$2 ${3##*/}" = "install dnbg-workflow" ] && { echo "dnbg-practices 2.0.0" >"$STATE/agy"; exit 1; }'
    tail -n +3 "$TMP/bin/agy"
  } >"$TMP/agy"
  cat "$TMP/agy" >"$TMP/bin/agy"
  run -1 install agy
  [[ "$output" == *"  agy       dnbg-workflow 1.0.0, no longer installed"* ]]
}

@test "versions that cannot be read are called unknown, not unchanged" {
  stub agy <<<'exit 1'
  run -1 install agy
  [[ "$output" == *"changes are unknown: agy"* ]]
  [[ "$output" != *"No plugin version changed."* && "$output" != *"Changed:"* ]]
}

@test "one harness failing leaves the next to run" {
  stub_agy; stub_codex
  AGY_GIVES=1.0.0 run -1 install agy codex
  [[ "$output" == *"hook trust: result=OK"* ]]
  [[ "$output" == *"FAILED: agy" ]]
}

@test "claude: a fresh machine gets dnbg-all" {
  stub_claude
  run -0 install claude
  grep -qx 'claude plugin marketplace add dbaggott/dnbg-plugins' "$CALLS"
  grep -qx 'claude plugin install dnbg-all@dnbg' "$CALLS"
}

@test "claude: a partial install is updated, and other marketplaces' plugins are left alone" {
  stub_claude
  echo dbaggott/dnbg-plugins >"$STATE/csource"; echo 1.0.0 >"$STATE/claude/dnbg-practices"
  run -0 install claude
  [[ "$output" == *"ok     dnbg-practices 2.0.0"* ]]
  ! grep -qE 'plugin install|update other' "$CALLS"
}

@test "claude: a marketplace from elsewhere is reported, not removed" {
  stub_claude
  echo dbaggott/claude-plugins >"$STATE/csource"
  run -1 install claude
  [[ "$output" == *"comes from dbaggott/claude-plugins"* ]]
  ! grep -q 'marketplace remove' "$CALLS"
}

@test "codex: a marketplace on the repo's former name is moved, keeping the plugins installed" {
  stub_codex
  echo https://github.com/dbaggott/claude-plugins.git >"$STATE/source"; echo 1.0.0 >"$STATE/codex/dnbg-practices"
  run -0 install codex
  [ "$(cat "$STATE/source")" = https://github.com/dbaggott/dnbg-plugins.git ]
  [[ "$output" == *"ok     dnbg-practices 2.0.0"* ]]
  [[ "$output" == *"dnbg-workflow is not installed; to add it: "* ]]
  ! grep -qE '(install|add) .*dnbg-workflow' "$CALLS"
}

@test "codex: a marketplace from anywhere else is reported, not removed" {
  stub_codex
  echo /home/me/dnbg-plugins-checkout >"$STATE/source"
  run -1 install codex
  [ "$(cat "$STATE/source")" = /home/me/dnbg-plugins-checkout ]
}

@test "codex: hooks left untrusted fail the run" {
  TRUST="result=ERROR reason=no-answer" stub_codex
  run -1 install codex
  [[ "$output" == *"hook trust: result=ERROR reason=no-answer"* ]]
}

@test "opencode: the update waits for the plugin to load, and the newest copy counts" {
  stub_opencode
  run -0 install opencode
  [[ "$output" != *"not configured"* ]]
  [[ "$output" == *"ok     dnbg-workflow 2.0.0"* ]]
}

@test "opencode: a stale newest copy fails" {
  stub_opencode 1.5.0
  run -1 install opencode
  [[ "$output" == *"STALE  dnbg-workflow 1.5.0"* ]]
}

@test "a merged change waiting for its release is named without failing the run" {
  stub_agy
  run -0 install agy
  [[ "$output" != *"RELEASE PENDING"* ]]
  mkdir -p "$SRC/changelog.d/dnbg-workflow"
  echo change >"$SRC/changelog.d/dnbg-workflow/x.md"
  commit_src
  run -0 install agy
  [[ "$output" == *"RELEASE PENDING: dnbg-workflow has merged changes not yet released (now 2.0.0)"* ]]
}

@test "a harness named but not installed fails the run" {
  stub_agy
  run -1 install agy codex
  [[ "$output" == *"FAILED: codex"* ]]
}

@test "a release made during the run is not called stale" {
  stub_agy
  # The first install publishes 3.0.0, and every install gives it.
  { echo '[ "$2" = install ] && [ ! -f "$STATE/released" ] && {'
    echo '  : >"$STATE/released"'
    echo "  for p in dnbg-workflow dnbg-practices; do echo '{\"name\":\"'\$p'\",\"version\":\"3.0.0\"}' >\"$SRC/\$p/.claude-plugin/plugin.json\"; done"
    echo "  git -C \"$SRC\" -c user.name=t -c user.email=t@t commit -qam release"
    echo '}'
  } >"$TMP/release"
  { head -2 "$TMP/bin/agy"; cat "$TMP/release"; tail -n +3 "$TMP/bin/agy"; } >"$TMP/agy" && cat "$TMP/agy" >"$TMP/bin/agy"
  AGY_GIVES=3.0.0 run -0 install agy
  [[ "$output" == *"ok     dnbg-workflow 3.0.0"* ]]
}

@test "claude: a project-scope install is updated in its project, and nothing is added at user scope" {
  stub_claude
  echo dbaggott/dnbg-plugins >"$STATE/csource"
  mkdir "$TMP/project"
  CLAUDE_MORE="[{\"id\":\"dnbg-practices@dnbg\",\"version\":\"2.0.0\",\"scope\":\"project\",\"projectPath\":\"$TMP/project\"},
    {\"id\":\"dnbg-workflow@dnbg\",\"version\":\"1.0.0\",\"scope\":\"project\",\"projectPath\":\"$TMP/gone\"}]" run -0 install claude
  grep -qx 'claude plugin update dnbg-practices@dnbg --scope project' "$CALLS"
  ! grep -qE 'plugin install|update dnbg-workflow' "$CALLS"
}

@test "claude: installs of one plugin in several places are compared each with itself" {
  stub_claude
  echo dbaggott/dnbg-plugins >"$STATE/csource"
  echo 1.0.0 >"$STATE/claude/dnbg-practices"
  mkdir "$TMP/my project"
  CLAUDE_MORE="[{\"id\":\"dnbg-practices@dnbg\",\"version\":\"2.0.0\",\"scope\":\"project\",\"projectPath\":\"$TMP/my project\"}]" run -0 install claude
  [ "$(grep -c -- '->' <<<"$output")" = 1 ]
  [[ "$output" == *"  claude    dnbg-practices 1.0.0 -> 2.0.0
"* ]]
}

@test "claude: a change in a project names the project" {
  stub_claude
  echo dbaggott/dnbg-plugins >"$STATE/csource"
  mkdir "$TMP/my project"
  # The project's install is on 1.0.0 until its update.
  { head -2 "$TMP/bin/claude"
    echo '[ "$2 $5" = "update project" ] && { : >"$STATE/updated"; exit; }'
    echo "v=1.0.0; [ -f \"\$STATE/updated\" ] && v=2.0.0"
    echo "CLAUDE_MORE='[{\"id\":\"dnbg-practices@dnbg\",\"version\":\"'\$v'\",\"scope\":\"project\",\"projectPath\":\"$TMP/my project\"}]'"
    tail -n +3 "$TMP/bin/claude"
  } >"$TMP/claude"
  cat "$TMP/claude" >"$TMP/bin/claude"
  run -0 install claude
  [[ "$output" == *"  claude    dnbg-practices 1.0.0 -> 2.0.0 (in $TMP/my project)"* ]]
}

@test "claude: a checkout whose path contains the repo's name is not taken for the repo" {
  stub_claude
  echo /src/github.com/dbaggott/dnbg-plugins >"$STATE/csource"
  run -1 install claude
  [[ "$output" == *"comes from /src/github.com/dbaggott/dnbg-plugins"* ]]
}

@test "codex: a disabled plugin is left alone" {
  stub_codex
  echo "1.0.0 off" >"$STATE/codex/dnbg-workflow"; echo 1.0.0 >"$STATE/codex/dnbg-practices"
  run -0 install codex
  [[ "$output" == *"dnbg-workflow is disabled, so not updated"* ]]
  ! grep -q 'plugin add dnbg-workflow' "$CALLS"
}

@test "codex: a bash too old for the trust script is named" {
  stub_codex
  printf '#!/bin/sh\n[ "$2" = -c ] && exit 1\nexec /usr/bin/env "$@"\n' >"$TMP/env"
  rm "$TMP/bin/env"; cp "$TMP/env" "$TMP/bin/env"; chmod +x "$TMP/bin/env"
  run -1 install codex
  [[ "$output" == *"needs bash 4 or newer"* ]]
}

# Writes opencode's config, naming <plugins>, a JSON array.
opencode_config() {
  mkdir -p "$XDG_CONFIG_HOME/opencode"
  jq -n --argjson p "$1" '{permission: {external_directory: {"~/git/dnbg-plugins/**": "allow"}}, plugins: $p}' \
    >"$XDG_CONFIG_HOME/opencode/opencode.json"
}

@test "opencode: another spec for the plugins is reported, not doubled" {
  stub_opencode
  local spec
  for spec in github:dbaggott/dnbg-plugins github:dbaggott/dnbg-plugins#v1 git+https://github.com/dbaggott/dnbg-plugins.git; do
    opencode_config "[\"$spec\"]"
    run -1 install opencode
    [[ "$output" == *"opencode plugin remove \"$spec\""* ]]
  done
  ! grep -q 'plugin add' "$CALLS"
}

@test "opencode: other plugins and paths that resemble the repo's name are ignored" {
  stub_opencode
  opencode_config '["github:anthropics/claude-plugins-official", "github:dbaggott/dnbg-plugins-history", "github:dbaggott/dnbg-plugins#main"]'
  run -0 install opencode
}

@test "codex: a checkout whose path contains the former name is reported, not removed" {
  stub_codex
  echo /src/github.com/dbaggott/claude-plugins >"$STATE/source"
  run -1 install codex
  [[ "$output" == *"comes from /src/github.com/dbaggott/claude-plugins"* ]]
  ! grep -q 'marketplace remove' "$CALLS"
}
