#!/usr/bin/env bash
# Installs or updates dnbg-inbox on this machine from a checkout of this repo:
# builds the core into a folder on the login shell's PATH and, where Herdr is
# installed, links the mod into Herdr's mods folder, docks it and installs
# the banner notifier. Run it again after pulling; every step is safe to
# repeat.
#
# By default it installs from the repo's main checkout, even when run from a
# linked worktree, so that removing a worktree does not leave Herdr's mod link
# pointing at nothing. --here installs from the checkout this script is in,
# for trying a branch.
#
#   install-inbox.sh [--here] [--layout <name>]
#
# DNBG_INBOX_BIN names the folder for the core, ~/.local/bin by default (not
# GOBIN, which version managers set to a folder of their own). --layout is
# the Herdr layout dock.sh docks the inbox in, herdr-inbox by default.
# Exits 0 when every step is done, 1 when one is left for you (each says
# what to do), 2 on a usage error.
set -euo pipefail

usage() { echo "usage: install-inbox.sh [--here] [--layout <name>]" >&2; exit 2; }

here=$(cd "$(dirname "$0")" && pwd)
from_main=true
layout=herdr-inbox
while [ $# -gt 0 ]; do
  case $1 in
    --here) from_main=false ;;
    --layout) [ $# -ge 2 ] || usage; layout=$2; shift ;;
    *) usage ;;
  esac
  shift
done

src=$here
if $from_main && common=$(git -C "$here" rev-parse --path-format=absolute --git-common-dir 2>/dev/null); then
  src="$(dirname "$common")/dnbg-inbox"
fi

left=0
say() { echo "install-inbox.sh: $*"; }
todo() { echo "install-inbox.sh: TODO: $*" >&2; left=1; }

# The core. Herdr, started from the Dock or Finder, runs programs with the
# login shell's PATH, so the core and hc must be on that one.
bin=${DNBG_INBOX_BIN:-$HOME/.local/bin}
command -v go >/dev/null || { echo "install-inbox.sh: go is not on PATH" >&2; exit 1; }
mkdir -p "$bin"
(cd "$src/core" && GOBIN="$bin" go install ./cmd/dnbg-inbox)
say "installed $bin/dnbg-inbox from $src"
# shellcheck disable=SC2016 # expanded by the login shell
login_path=$("${SHELL:-/bin/zsh}" -lc 'printf %s "$PATH"')
case ":$login_path:" in
  *":$bin:"*) ;;
  *) todo "$bin is not on your login shell's PATH; add it, or rerun with DNBG_INBOX_BIN set to a folder that is" ;;
esac
PATH=$login_path command -v hc >/dev/null || todo "Herdr's hc is not on your login shell's PATH"
PATH=$login_path command -v gh >/dev/null || todo "gh is not on your login shell's PATH; cards about pull requests need it"

# The merge performer is dnbg-workflow's to record, from the harness that
# installed it.
record="${XDG_CONFIG_HOME:-$HOME/.config}/dnbg-inbox/config.json"
if ! jq -e '.performer? | strings' "$record" >/dev/null 2>&1; then
  todo "no merge performer recorded in $record; run dnbg-workflow's setup (/dnbg-workflow:setup) so merge cards offer Merge"
fi

if ! command -v herdr-app >/dev/null; then
  say "Herdr is not installed here, so the core is all this machine needs"
  exit "$left"
fi

# The mod.
mods="${HERDR_APP_HOME:-$HOME/.config/herdr-app}/mods"
link="$mods/dnbg-inbox"
target="$src/surfaces/herdr-mod"
if [ -e "$link" ] && [ ! -L "$link" ]; then
  echo "install-inbox.sh: $link is not a symlink; move it away and run this again" >&2
  exit 1
fi
old=$(readlink "$link" 2>/dev/null || true)
mkdir -p "$mods"
ln -sfn "$target" "$link"
touch -h "$link"
say "linked $link -> $target"

# Herdr reports a mod whose link moved as missing until the layout is
# switched away and back; dock.sh switches back.
if [ -n "$old" ] && [ "$old" != "$target" ]; then
  herdr-app "do" layout.switch '{"name":"main"}' >/dev/null 2>&1 || true
fi
if ! "$target/dock.sh" "$layout"; then
  todo "docking failed; with a Herdr window open, run: $target/dock.sh $layout"
fi

# The banner notifier, once per Mac.
if [ -d "$HOME/Applications/Herdr Inbox.app" ]; then
  say "the banner notifier is installed; after updating terminal-notifier or Herdr, run $target/notifier.sh"
elif ! command -v terminal-notifier >/dev/null; then
  todo "for banners, run: brew install terminal-notifier && $target/notifier.sh"
elif ! "$target/notifier.sh"; then
  todo "the banner notifier is not working; see above, then run $target/notifier.sh"
fi

exit "$left"
