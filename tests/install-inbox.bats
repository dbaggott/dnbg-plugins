#!/usr/bin/env bats
#
# Tests for dnbg-inbox/install-inbox.sh. Each test copies the installer, with
# the real dock.sh and notifier.sh, into a throwaway repo whose main checkout is
# $R/main, and runs it with go, herdr-app, hc and gh stubbed. The login shell
# is a stub that prints a line of noise before running its command with
# $LOGIN_PATH, as a chatty startup file would. herdr-app records each call in
# $D/herdr and, for layout.clone, writes a layout shaped like Herdr's main one.

SRC="${BATS_TEST_DIRNAME}/../dnbg-inbox"

bats_require_minimum_version 1.5.0

setup() {
  # Resolved, as git worktree list prints it (/var is a link on macOS).
  T=$(cd "$BATS_TEST_TMPDIR" && pwd -P)
  export D="$T/data" HOME="$T/home"; mkdir -p "$D" "$HOME/Applications/Herdr Inbox.app"
  export HERDR_APP_HOME="$T/herdr-app" DNBG_INBOX_HERDR_APP="$T/Herdr.app"
  export DNBG_INBOX_BIN="$T/bin"
  mkdir -p "$DNBG_INBOX_HERDR_APP"
  unset XDG_CONFIG_HOME GOBIN

  STUB="$T/stub"; mkdir -p "$STUB"
  cat > "$STUB/go" <<'SH'
#!/usr/bin/env bash
echo "$PWD $*" >> "$D/go"
: > "$GOBIN/dnbg-inbox"
SH
  cat > "$STUB/herdr-app" <<'SH'
#!/usr/bin/env bash
echo "$*" >> "$D/herdr"
case "$2" in
  layout.clone)
    as=$(jq -r .as <<<"$3"); mkdir -p "$HERDR_APP_HOME/layouts"
    jq -n '{id: "root", type: "row", children: [
             {id: "tabs", type: "block", content: {mod: "tabs"}},
             {id: "panel", type: "column", children: [{id: "panel-body", type: "stack", children: []}]}]}' \
      > "$HERDR_APP_HOME/layouts/$as.json" ;;
esac
SH
  printf '#!/usr/bin/env bash\n' > "$STUB/hc"
  printf '#!/usr/bin/env bash\n' > "$STUB/gh"
  cat > "$STUB/login-shell" <<'SH'
#!/usr/bin/env bash
echo "welcome from a startup file"
PATH=$LOGIN_PATH exec bash -c "$2"
SH
  chmod +x "$STUB"/*
  # Only the tools the scripts use, so a terminal-notifier installed on this
  # machine is not found and run.
  for tool in jq git; do ln -s "$(command -v "$tool")" "$STUB/$tool"; done
  export SHELL="$STUB/login-shell" PATH="$STUB:/usr/bin:/bin"
  export LOGIN_PATH="$DNBG_INBOX_BIN:$STUB:/usr/bin:/bin"

  R="$T/repo"
  make_repo "$R/main"
}

# <dir>: a git repo holding the installer and the mod's scripts.
make_repo() {
  mkdir -p "$1/dnbg-inbox/core" "$1/dnbg-inbox/surfaces/herdr-mod"
  cp "$SRC/install-inbox.sh" "$1/dnbg-inbox/"
  cp "$SRC/surfaces/herdr-mod/dock.sh" "$SRC/surfaces/herdr-mod/notifier.sh" "$1/dnbg-inbox/surfaces/herdr-mod/"
  touch "$1/dnbg-inbox/core/go.mod"
  git -C "$1" init -q -b main
  git -C "$1" add -A
  git -C "$1" -c user.name=t -c user.email=t@t commit -q -m init
}

link() { readlink "$HERDR_APP_HOME/mods/dnbg-inbox"; }

@test "a bad flag is a usage error" {
  run "$R/main/dnbg-inbox/install-inbox.sh" --bogus
  [ "$status" -eq 2 ]
  [[ "$output" == *"usage: install-inbox.sh"* ]]
}

@test "without Herdr it installs the core alone" {
  rmdir "$DNBG_INBOX_HERDR_APP"
  run "$R/main/dnbg-inbox/install-inbox.sh"
  [ "$status" -eq 0 ]
  [ -f "$DNBG_INBOX_BIN/dnbg-inbox" ]
  [[ "$output" == *"Herdr is not installed here"* ]]
  [ ! -e "$HERDR_APP_HOME/mods/dnbg-inbox" ]
}

@test "startup-file output does not hide what is on the login PATH" {
  rmdir "$DNBG_INBOX_HERDR_APP"
  run "$R/main/dnbg-inbox/install-inbox.sh"
  [[ "$output" != *"TODO"* ]]
}

@test "a core folder off the login PATH is a TODO" {
  rmdir "$DNBG_INBOX_HERDR_APP"
  LOGIN_PATH="$STUB:/usr/bin:/bin" run "$R/main/dnbg-inbox/install-inbox.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"TODO: $DNBG_INBOX_BIN is not on your login shell's PATH"* ]]
}

@test "from a worktree it links and docks the main checkout's mod" {
  git -C "$R/main" worktree add -q "$R/wt" -b wt
  run "$R/wt/dnbg-inbox/install-inbox.sh"
  [ "$status" -eq 0 ]
  [ "$(link)" = "$R/main/dnbg-inbox/surfaces/herdr-mod" ]
  grep -q "^$R/main/dnbg-inbox/core install" "$D/go"
  jq -e '[.. | objects | select(.content.mod? == "dnbg-inbox")] | length == 2' "$HERDR_APP_HOME/layouts/herdr-inbox.json"
  # A first link has no stale mod to clear, so only dock.sh's switch runs.
  [ "$(grep -c layout.switch "$D/herdr")" -eq 1 ]
}

@test "--here links the worktree's mod" {
  git -C "$R/main" worktree add -q "$R/wt" -b wt
  run "$R/wt/dnbg-inbox/install-inbox.sh" --here
  [ "$status" -eq 0 ]
  [ "$(link)" = "$R/wt/dnbg-inbox/surfaces/herdr-mod" ]
}

@test "a moved link switches away from the layout before docking" {
  mkdir -p "$HERDR_APP_HOME/mods"
  ln -s "$T/gone" "$HERDR_APP_HOME/mods/dnbg-inbox"
  run "$R/main/dnbg-inbox/install-inbox.sh"
  [ "$status" -eq 0 ]
  [ "$(link)" = "$R/main/dnbg-inbox/surfaces/herdr-mod" ]
  grep -q 'layout.switch {"name":"main"}' "$D/herdr"
}

@test "a folder at the link path is left alone" {
  mkdir -p "$HERDR_APP_HOME/mods/dnbg-inbox"
  run "$R/main/dnbg-inbox/install-inbox.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"is not a symlink"* ]]
  [ ! -L "$HERDR_APP_HOME/mods/dnbg-inbox" ]
}

@test "worktrees of a bare repo need --here" {
  git clone -q --bare "$R/main" "$R/bare.git"
  git -C "$R/bare.git" worktree add -q "$R/bwt" main
  run "$R/bwt/dnbg-inbox/install-inbox.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"run with --here"* ]]
  run "$R/bwt/dnbg-inbox/install-inbox.sh" --here
  [ "$status" -eq 0 ]
  [ "$(link)" = "$R/bwt/dnbg-inbox/surfaces/herdr-mod" ]
}

@test "a missing notifier is a TODO naming terminal-notifier" {
  rm -r "$HOME/Applications/Herdr Inbox.app"
  run "$R/main/dnbg-inbox/install-inbox.sh"
  [ "$status" -eq 1 ]
  [[ "$output" == *"brew install terminal-notifier"* ]]
}
