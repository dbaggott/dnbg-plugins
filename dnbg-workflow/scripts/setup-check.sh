#!/usr/bin/env bash
# What a dnbg-workflow install still needs, for the `setup` skill. Read-only.
#
#   setup-check.sh
#
# One line per check, then exactly one result line, then exit 0:
#   check=tools state=<ok|missing> missing=<tool,…|none>
#   check=gh-auth state=<ok|none|unknown>
#   check=client state=<ok|below|unknown> harness=<name> version=<x.y.z|unknown> floor=<x.y.z|unknown> [update=<instruction>]
#   check=owners state=<set|empty> [value=<owner,…>]
#   check=roles state=<ok|unconfigured|error|unknown> configured=<role,…|none> fallback=<role,…|none> unconfigured=<role,…|none> [reason=<reason>]
#   check=retrospectives state=<on|off>
#   check=version-stamp state=<on|off>
#   check=auto-run-spec-reviews state=<on|off>
#   check=auto-start-pr-reviewer state=<on|off>
#   check=setup-notice state=<on|off>
#   check=main-session-handoff-size value=<tokens>
#   check=dispatched-handoff-size value=<tokens>
#   check=plugins state=<ok|unknown> self=<plugin@marketplace|none> installed=<plugin,…|none>
#   check=auto-update state=<on|off|unknown> [marketplace=<name>]
#   check=plugin-options plugin=<name> state=<ok|unknown> [values=<json>]
#   check=merge-performer state=<ok|missing|broken|unknown> record=<file> [performer=<dir>]
#   check=<harness check> state=<ok|open|unknown> …
#   result=OK setup=<complete|incomplete> open=<check,…|none>
#   result=ERROR reason=bad-args
#
# `open` names the checks that leave setup incomplete: `tools` missing,
# `gh-auth` none, `client` below, `owners` empty, and `roles` unconfigured
# or error. `unknown` is a check that could not be read, and is never open:
# `gh-auth` without `gh`, `client` when the harness's entries give no version
# or no floor, `roles` and `plugins` without `jq`,
# `plugins` without Claude Code's record of installs, `auto-update` without
# `jq`, at `self=none` or with no entry for the marketplace. `retrospectives`,
# `version-stamp`, `auto-run-spec-reviews`, `auto-start-pr-reviewer`,
# `setup-notice`, the two handoff sizes, `plugins`, `auto-update`,
# `plugin-options` and `merge-performer` are never open.
#
# The harness's own checks are its lib-harness.sh entry's,
# `harness_setup_checks`, open at `state=open`; on Codex, `codex-sandbox` and
# `codex-trust`.
#
# `client` is the running harness's version and floor, from its lib-harness.sh
# entries, and at `below` ends on `update=` and the harness's instruction for
# updating, which runs to the end of the line.
#
# The options are the ones in force, as `options.sh` resolves them. `owners`
# is set when it names an account. A handoff size is the option when it is a
# positive whole number, else its default.
#
# `roles` is `as-role.sh --roles`, whose ERROR reason is passed through.
# `gh-auth` asks `gh` for its stored login with no token in the environment, as
# the resolver reads the operator's, and makes no network call. `plugins` reads
# Claude Code's record of installs at any scope, `plugins/installed_plugins.json`
# under its config directory: `self` is the id of the install this script is
# running from, matched on its path, and
# `installed` lists which of its marketplace's other plugins are there. A copy
# loaded with `--plugin-dir` is not a recorded install, so its `self` is `none`
# whatever else is installed. `auto-update` is for the marketplace in `self`,
# whose entry it reads from both places the setting is written:
# `plugins/known_marketplaces.json` and `extraKnownMarketplaces` in the user's
# `settings.json`. It is `on` when either entry has `autoUpdate` true, unless
# `DISABLE_AUTOUPDATER` is set without `FORCE_AUTOUPDATE_PLUGINS=1`, which stops
# plugin updates whatever the entries say. `plugin-options` is a line for each
# of `dnbg-agent-summaries`, `dnbg-comforts` and `dnbg-work-summary` that is
# installed, with the options its own copy of the resolver prints, read from
# its user-scope install, else its first; `unknown` when that cannot be run,
# as for a release from before the options file.
#
# `merge-performer` is the record `record-merge-performer.sh` writes, read as
# dnbg-inbox reads it: `missing` with no file or no `performer` in it,
# `broken` when the file is not a JSON object, its `performer` is not a
# string, or its directory lacks an executable `merge-command.sh` or
# `merge-pr.sh`, and `unknown` without `jq`.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../hooks/lib.sh
. "$HERE/../hooks/lib.sh"

TOOLS="jq git gh python3 openssl curl"
SIBLING_PLUGINS="dnbg-practices dnbg-work-summary dnbg-agent-summaries"
# shellcheck source=./options-admin.sh
. "$HERE/options-admin.sh"
# The plugins besides this one that have options of their own.
OPTION_PLUGINS=" $DNBG_PLUGINS "; OPTION_PLUGINS=${OPTION_PLUGINS/ dnbg-workflow / }

[ $# -eq 0 ] || { echo "result=ERROR reason=bad-args"; exit 0; }

on_or_off() {  # <true|false>
  if [ "$1" = true ]; then echo on; else echo off; fi
}

has() { command -v "$1" >/dev/null 2>&1; }

OPEN=""
open() { OPEN="${OPEN:+$OPEN,}$1"; }

MISSING=""
for tool in $TOOLS; do
  has "$tool" || MISSING="${MISSING:+$MISSING,}$tool"
done
if [ -z "$MISSING" ]; then
  echo "check=tools state=ok missing=none"
else
  echo "check=tools state=missing missing=$MISSING"; open tools
fi

if ! has gh; then
  echo "check=gh-auth state=unknown"
elif env -u GH_TOKEN -u GITHUB_TOKEN gh auth token </dev/null >/dev/null 2>&1; then
  echo "check=gh-auth state=ok"
else
  echo "check=gh-auth state=none"; open gh-auth
fi

# 0 when <a> is at or above <b>, both x.y.z.
version_at_least() {  # <a> <b>
  local a b i
  IFS=. read -ra a <<<"$1"; IFS=. read -ra b <<<"$2"
  for i in 0 1 2; do
    [ "${a[i]}" -gt "${b[i]}" ] && return 0
    [ "${a[i]}" -lt "${b[i]}" ] && return 1
  done
  return 0
}

CONFIG_DIR="${CLAUDE_CONFIG_DIR:-${HOME:-}/.claude}"
RECORD="$CONFIG_DIR/plugins/installed_plugins.json"

VERSION=$(harness_client_version)
FLOOR=$(harness_client_floor)
CLIENT="harness=$HARNESS version=${VERSION:-unknown} floor=${FLOOR:-unknown}"
if [ -z "$VERSION" ] || [ -z "$FLOOR" ]; then
  echo "check=client state=unknown $CLIENT"
elif version_at_least "$VERSION" "$FLOOR"; then
  echo "check=client state=ok $CLIENT"
else
  echo "check=client state=below $CLIENT update=$(harness_phrase client-update)"; open client
fi

# Commas alone name nobody.
OWNERS=$(option owners)
if [ -n "${OWNERS//,/}" ]; then
  echo "check=owners state=set value=$OWNERS"
else
  echo "check=owners state=empty"; open owners
fi

if ! has jq; then
  echo "check=roles state=unknown configured=none fallback=none unconfigured=none"
else
  LINE=$("$HERE/as-role.sh" --roles 2>/dev/null || true)
  case "$LINE" in
    "result=OK configured="*" unconfigured=none")
      echo "check=roles state=ok ${LINE#result=OK }" ;;
    "result=OK configured="*)
      echo "check=roles state=unconfigured ${LINE#result=OK }"; open roles ;;
    "result=ERROR reason="*)
      echo "check=roles state=error configured=none fallback=none unconfigured=none ${LINE#result=ERROR }"; open roles ;;
    *)
      echo "check=roles state=error configured=none fallback=none unconfigured=none reason=no-answer"; open roles ;;
  esac
fi

echo "check=retrospectives state=$(on_or_off "$(option retrospectives)")"
echo "check=version-stamp state=$(on_or_off "$(option version_stamp)")"
echo "check=auto-run-spec-reviews state=$(on_or_off "$(option auto_run_spec_reviews)")"
echo "check=auto-start-pr-reviewer state=$(on_or_off "$(option auto_start_pr_reviewer)")"
echo "check=setup-notice state=$(on_or_off "$(option setup_notice)")"
echo "check=main-session-handoff-size value=$(option main_session_handoff_size)"
echo "check=dispatched-handoff-size value=$(option dispatched_handoff_size)"

# Each entry reads `true` or `false` by its `autoUpdate`, and nothing when the
# file holds no entry for the marketplace or cannot be read.
auto_update_line() {  # <marketplace>
  local known extra
  known=$(jq -r --arg m "$1" '.[$m] | objects | .autoUpdate == true' \
    "$CONFIG_DIR/plugins/known_marketplaces.json" 2>/dev/null || true)
  extra=$(jq -r --arg m "$1" '.extraKnownMarketplaces[$m] | objects | .autoUpdate == true' \
    "$CONFIG_DIR/settings.json" 2>/dev/null || true)
  if [ -z "$known$extra" ]; then
    echo "check=auto-update state=unknown marketplace=$1"
  elif [ -n "${DISABLE_AUTOUPDATER:-}" ] && [ "${FORCE_AUTOUPDATE_PLUGINS:-}" != 1 ]; then
    echo "check=auto-update state=off marketplace=$1"
  elif [ "$known" = true ] || [ "$extra" = true ]; then
    echo "check=auto-update state=on marketplace=$1"
  else
    echo "check=auto-update state=off marketplace=$1"
  fi
}
if has jq && KEYS=$(jq -r '.plugins | keys[]' "$RECORD" 2>/dev/null); then
  ROOT=$(cd "$HERE/.." && pwd)
  SELF=$(jq -r --arg a "$ROOT" --arg b "$(cd "$ROOT" && pwd -P)" '
    first(.plugins | to_entries[]
          | select(any(.value[]?; .installPath == $a or .installPath == $b)) | .key) // empty' \
    "$RECORD" 2>/dev/null || true)
  INSTALLED=""
  for plugin in $SIBLING_PLUGINS; do
    case $'\n'"$KEYS" in *$'\n'"$plugin@"*) INSTALLED="${INSTALLED:+$INSTALLED,}$plugin" ;; esac
  done
  echo "check=plugins state=ok self=${SELF:-none} installed=${INSTALLED:-none}"
  if [ -n "$SELF" ]; then
    auto_update_line "${SELF#*@}"
  else
    echo "check=auto-update state=unknown"
  fi

  # Each installed plugin's options, as its own copy of the resolver gives them.
  for plugin in $OPTION_PLUGINS; do
    grep -q "^$plugin@" <<<"$KEYS" || continue
    AT=$(jq -r --arg p "$plugin" '
      first(.plugins | to_entries[] | select(.key | startswith($p + "@")) | .value
            | (map(select(.scope == "user")) + .)[0].installPath // empty)' "$RECORD" 2>/dev/null || true)
    if [ -n "$AT" ] && VALUES=$("$AT/scripts/options.sh" --json 2>/dev/null) && [ -n "$VALUES" ]; then
      echo "check=plugin-options plugin=$plugin state=ok values=$VALUES"
    else
      echo "check=plugin-options plugin=$plugin state=unknown"
    fi
  done
else
  echo "check=plugins state=unknown self=none installed=none"
  echo "check=auto-update state=unknown"
fi

PERFORMER_RECORD="${XDG_CONFIG_HOME:-${HOME:-}/.config}/dnbg-inbox/config.json"
if ! has jq; then
  echo "check=merge-performer state=unknown record=$PERFORMER_RECORD"
elif [ ! -e "$PERFORMER_RECORD" ]; then
  echo "check=merge-performer state=missing record=$PERFORMER_RECORD"
elif ! PERFORMER=$(jq -er 'objects | if has("performer") then .performer else "" end | strings' "$PERFORMER_RECORD" 2>/dev/null); then
  echo "check=merge-performer state=broken record=$PERFORMER_RECORD"
elif [ -z "$PERFORMER" ]; then
  echo "check=merge-performer state=missing record=$PERFORMER_RECORD"
elif [ -f "$PERFORMER/merge-command.sh" ] && [ -x "$PERFORMER/merge-command.sh" ] &&
  [ -f "$PERFORMER/merge-pr.sh" ] && [ -x "$PERFORMER/merge-pr.sh" ]; then
  echo "check=merge-performer state=ok record=$PERFORMER_RECORD performer=$PERFORMER"
else
  echo "check=merge-performer state=broken record=$PERFORMER_RECORD performer=$PERFORMER"
fi

while IFS= read -r LINE; do
  [ -n "$LINE" ] || continue
  echo "$LINE"
  if [[ $LINE =~ ^check=([a-z0-9-]+)\ state=open ]]; then open "${BASH_REMATCH[1]}"; fi
done < <(harness_setup_checks)

if [ -z "$OPEN" ]; then
  echo "result=OK setup=complete open=none"
else
  echo "result=OK setup=incomplete open=$OPEN"
fi
