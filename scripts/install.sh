#!/usr/bin/env bash
# Installs the dnbg plugins, or updates them to the latest release, in every
# harness on this machine that they support.
#
#   scripts/install.sh                      every harness found
#   scripts/install.sh <harness>...         only those: claude, opencode, agy, codex
#   curl -fsSL https://raw.githubusercontent.com/dbaggott/dnbg-plugins/main/scripts/install.sh | bash
#
# Where some of the plugins are already installed, it updates those and adds no
# others, naming those that are missing where each is installed on its own. It
# compares each installed version with the one on main,
# since a harness can report success without having updated, and exits 1 when a
# harness did not end on it. It ends by listing each version that changed.
#
# Runs on macOS's bash 3.2.
set -uo pipefail

REPO=dbaggott/dnbg-plugins
FORMER_REPO=dbaggott/claude-plugins  # gets no releases
URL=https://github.com/$REPO
OPENCODE_SPEC="github:$REPO#main"

latest() { jq -r .version "$SRC/$1/.claude-plugin/plugin.json"; }

# Reports one plugin; fails unless <installed> is the latest version.
verify() {  # <plugin> <installed>
  local want; want=$(latest "$1")
  # The harness may have fetched a release made since this run's own copy.
  if [ "$2" != "$want" ]; then
    git -C "$SRC" fetch -q --depth 1 origin HEAD && git -C "$SRC" reset -q --hard FETCH_HEAD
    want=$(latest "$1")
  fi
  if [ "$2" = "$want" ]; then
    echo "  ok     $1 $2"
  else
    echo "  STALE  $1 ${2:-not installed}, latest is $want"
    return 1
  fi
}

# Reads `<plugin> <version>` lines, verifying each; fails when there are none.
verify_all() {
  local rc=0 seen="" p v
  while read -r p v _; do seen=1; verify "$p" "$v" || rc=1; done
  [ -n "$seen" ] || { echo "  no dnbg plugin is installed"; return 1; }
  return $rc
}

# Names each of <plugins> that <installed> lacks, so an install that stopped part
# way is not mistaken for a choice.
name_missing() {  # <installed> <plugins> <install command, %s for the plugin>
  local p
  for p in $2; do
    # shellcheck disable=SC2059  # the command is a format
    grep -q "^$p " <<<"$1" || echo "  --     $p is not installed; to add it: $(printf "$3" "$p")"
  done
}

is_repo() {  # <marketplace source> <owner/repo>
  case ${1%.git} in
    "$2"|"https://github.com/$2"|"git@github.com:$2"|"ssh://git@github.com/$2") ;;
    *) return 1 ;;
  esac
}

wrong_source() {  # <source> <harness>
  echo "  the dnbg marketplace comes from $1, not $REPO."
  echo "  To switch, run \`$2 plugin marketplace remove dnbg\`, which may uninstall its plugins, then this again."
}

# `<plugin> <version> <scope> <project>` for each install, <project> being empty
# at user scope. One whose project is gone is left out.
claude_installed() {
  local p v scope project
  claude plugin list --json \
    | jq -r '.[] | select(.id | endswith("@dnbg")) | "\(.id | rtrimstr("@dnbg")) \(.version) \(.scope) \(.projectPath // "")"' \
    | while read -r p v scope project; do
        [ -z "$project" ] || [ -d "$project" ] || continue
        echo "$p $v $scope $project"
      done
}

update_claude() {
  local rc=0 source installed p v scope project
  source=$(claude plugin marketplace list --json | jq -r '.[] | select(.name == "dnbg") | .repo // .url // .path // "elsewhere"') || return 1
  if [ -z "$source" ]; then
    claude plugin marketplace add "$REPO" || return 1
  elif is_repo "$source" "$REPO"; then
    claude plugin marketplace update dnbg || return 1
  else
    # Not removed here: Claude Code uninstalls a removed marketplace's plugins.
    wrong_source "$source" claude
    return 1
  fi
  installed=$(claude_installed) || return 1
  if [ -z "$installed" ]; then
    claude plugin install dnbg-all@dnbg || return 1
  else
    while read -r p v scope project; do
      (cd "${project:-.}" && claude plugin update "$p@dnbg" --scope "$scope" </dev/null) || rc=1
    done <<<"$installed"
  fi
  installed=$(claude_installed) || return 1
  verify_all <<<"$installed" || rc=1
  return $rc
}

# `<plugin> <version>` for each plugin in the newest copy opencode has fetched.
opencode_installed() {
  local newest="" dir manifest
  for dir in "${XDG_CACHE_HOME:-$HOME/.cache}"/opencode/npm/git-dnbg-plugins-*/*/; do
    dir=${dir%/}
    # Each copy's directory is named for the time it was fetched.
    if [ -z "$newest" ] || [ "${dir##*/}" -gt "${newest##*/}" ] 2>/dev/null; then newest=$dir; fi
  done
  for manifest in "$newest"/node_modules/dnbg-plugins/*/.claude-plugin/plugin.json; do
    [ -f "$manifest" ] || continue
    jq -r '"\(.name) \(.version)"' "$manifest"
  done
}

update_opencode() {
  local other p
  # opencode would load the plugins once for each spec that names them. Read from
  # the config, since `plugin list` shows each only once it has loaded.
  other=$(grep -vhE '^[[:space:]]*//' "${XDG_CONFIG_HOME:-$HOME/.config}"/opencode/opencode.json{,c} 2>/dev/null \
    | grep -oE "\"(github:|(git\\+)?(https://|ssh://git@)github\\.com/)$REPO(\\.git)?(#[^\"]*)?\"" \
    | grep -vxF "\"$OPENCODE_SPEC\"")
  if [ -n "$other" ]; then
    echo "  opencode's config names the plugins by another source. To switch, run this, then the installer again:"
    while read -r p; do echo "    opencode plugin remove $p"; done <<<"$other"
    return 1
  fi
  opencode plugin add "$OPENCODE_SPEC" || return 1
  # opencode loads plugins on the first plugin query, which returns before they
  # are loaded, and `update` calls one that isn't loaded "not configured".
  for _ in {1..20}; do
    [[ $(opencode plugin list) == *"$OPENCODE_SPEC"* ]] && break
    sleep 0.5
  done
  opencode plugin update "$OPENCODE_SPEC" || return 1
  verify_all < <(opencode_installed)
}

agy_installed() {
  agy plugin list --json | jq -r '.[]? | select(.name | startswith("dnbg-")) | "\(.name) \(.version)"'
}

update_agy() {
  local rc=0 installed p v manifest shipped=""
  for manifest in "$SRC"/*/plugin.json; do shipped+="$(jq -r .name "$manifest")"$'\n'; done
  shipped=${shipped%$'\n'}
  installed=$(agy_installed) || return 1
  [ -n "$installed" ] || installed=$shipped
  while read -r p v; do
    agy plugin install "$URL/tree/main/$p" </dev/null || rc=1
  done <<<"$installed"
  installed=$(agy_installed) || return 1
  verify_all <<<"$installed" || rc=1
  name_missing "$installed" "$shipped" "agy plugin install $URL/tree/main/%s"
  return $rc
}

# `<plugin> <version> <enabled>` for each.
codex_installed() {
  codex plugin list --marketplace dnbg --json | jq -r '.installed[] | "\(.name) \(.version) \(.enabled)"'
}

update_codex() {
  local rc=0 source installed shipped p v enabled out trust=""
  source=$(codex plugin marketplace list --json \
    | jq -r '.marketplaces[] | select(.name == "dnbg") | .marketplaceSource.source // "elsewhere"') || return 1
  if is_repo "$source" "$FORMER_REPO"; then
    # Codex keeps a removed marketplace's plugins.
    codex plugin marketplace remove dnbg || return 1
    source=""
  fi
  if [ -z "$source" ]; then
    codex plugin marketplace add "$REPO" || return 1
  elif is_repo "$source" "$REPO"; then
    codex plugin marketplace upgrade dnbg || return 1
  else
    wrong_source "$source" codex
    return 1
  fi
  installed=$(codex_installed) || return 1
  shipped=$(jq -r '.plugins[].name' "$SRC/.agents/plugins/marketplace.json")
  while read -r p v enabled; do
    # `add`, which is how Codex updates a plugin, would enable it.
    if [ "$enabled" = false ]; then echo "  --     $p is disabled, so not updated"; continue; fi
    out=$(codex plugin add "$p@dnbg" --json </dev/null) || { rc=1; continue; }
    [ "$p" = dnbg-workflow ] && trust=$(jq -r .installedPath <<<"$out")/scripts/codex-config.sh
  done <<<"${installed:-$shipped}"
  installed=$(codex_installed) || return 1
  if grep -qv ' false$' <<<"$installed"; then
    verify_all < <(grep -v ' false$' <<<"$installed") || rc=1
  fi
  name_missing "$installed" "$shipped" "codex plugin add %s@dnbg"
  # Codex skips an updated plugin's hooks, silently, until they are trusted.
  if [ -n "$trust" ]; then
    # shellcheck disable=SC2016  # expanded by the bash it asks
    if ! env bash -c '[ "${BASH_VERSINFO[0]}" -ge 4 ]'; then
      echo "  hook trust: needs bash 4 or newer on PATH (macOS ships 3.2)."
      echo "  Until you trust dnbg's hooks in Codex's /hooks, or install a newer bash and run this again, Codex skips them."
      return 1
    fi
    out=$("$trust" trust)
    echo "  hook trust: $out"
    [[ $out == result=OK* ]] || rc=1
  fi
  return $rc
}

# Prints the version <installed> gives one install, which is a plugin and what
# follows its version, telling apart several installs of one plugin.
version_of() {  # <plugin> <rest> <installed>
  local p v rest
  while read -r p v rest; do
    if [ "$p $rest" = "$1 $2" ]; then echo "$v"; fi
  done <<<"$3"
}

# Prints a line for each install that differs between <before> and <after>, both
# as `<harness>_installed` prints them.
changes() {  # <harness> <before> <after>
  local p v rest old what where
  while read -r p rest; do
    [ -n "$p" ] || continue
    old=$(version_of "$p" "$rest" "$2")
    v=$(version_of "$p" "$rest" "$3")
    [ "$old" != "$v" ] || continue
    if [ -z "$old" ]; then what="$v, newly installed"
    elif [ -z "$v" ]; then what="$old, no longer installed"
    else what="$old -> $v"; fi
    case $rest in *" /"*) where=" (in /${rest#* /})" ;; *) where="" ;; esac
    printf '  %-9s %s %s%s\n' "$1" "$p" "$what" "$where"
  done < <(printf '%s\n' "$2" "$3" | while read -r p v rest; do echo "$p $rest"; done | sort -u)
}

# Names each plugin with changes merged to main but not yet released, which are
# those with a changelog fragment.
report_pending() {
  local dir plugin any=""
  for dir in "$SRC"/changelog.d/*/; do
    [ -d "$dir" ] || continue
    any=1
    plugin=$(basename "$dir")
    echo "RELEASE PENDING: $plugin has merged changes not yet released (now $(latest "$plugin"))"
  done
  [ -z "$any" ] || echo "Releases usually follow a merge within minutes; run this again then."
}

# Everything runs from here, so a download cut short runs nothing.
main() {
  local tool h named=$# found="" failed="" before after unread=""
  for h in "$@"; do
    case $h in
      claude|opencode|agy|codex) ;;
      *) echo "install.sh: unknown harness '$h' (claude, opencode, agy, codex)" >&2; exit 1 ;;
    esac
  done
  [ $# -gt 0 ] || set -- claude opencode agy codex
  for tool in git jq; do
    command -v "$tool" >/dev/null || { echo "install.sh: $tool is required" >&2; exit 1; }
  done

  TMP=$(mktemp -d) || exit 1
  trap 'rm -rf "${TMP:?}"' EXIT
  SRC=$TMP/repo
  git clone -q --depth 1 "$URL.git" "$SRC" || exit 1

  for h in "$@"; do
    echo "== $h"
    if ! command -v "$h" >/dev/null; then
      if [ "$named" -gt 0 ]; then echo "  not installed"; failed+=" $h"; else echo "  not installed, skipped"; fi
      continue
    fi
    found=1
    before=$("${h}_installed" </dev/null) || before=unread
    "update_$h" </dev/null || failed+=" $h"
    after=$("${h}_installed" </dev/null) || after=unread
    if [ "$before" = unread ] || [ "$after" = unread ]; then
      unread+=" $h"
    else
      changes "$h" "$before" "$after" >>"$TMP/changed"
    fi
  done

  echo
  if [ -s "$TMP/changed" ]; then
    echo "Changed:"
    cat "$TMP/changed"
    echo "Restart running sessions of these to pick it up."
  elif [ -n "$found" ] && [ -z "$unread" ]; then
    echo "No plugin version changed. Restart any session still open from before an earlier update."
  fi
  [ -z "$unread" ] || echo "Could not read the versions before and after, so changes are unknown:$unread"
  echo
  report_pending
  if [ -n "$failed" ]; then echo "FAILED:$failed"; exit 1; fi
  if [ -z "$found" ]; then echo "No supported harness found."; exit 1; fi
  echo "All on the latest release."
}

main "$@"
