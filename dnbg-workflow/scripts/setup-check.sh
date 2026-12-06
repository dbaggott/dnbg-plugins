#!/usr/bin/env bash
# What a dnbg-workflow install still needs, for the `setup` skill. Read-only.
#
#   setup-check.sh [--owners=<value>] [--retrospectives=<value>] [--version-stamp=<value>]
#                  [--auto-run-spec-reviews=<value>] [--auto-start-pr-reviewer=<value>]
#                  [--setup-notice=<value>]
#                  [--main-session-handoff-size=<value>] [--dispatched-handoff-size=<value>]
#
# One line per check, then exactly one result line, then exit 0:
#   check=tools state=<ok|missing> missing=<tool,…|none>
#   check=gh-auth state=<ok|none|unknown>
#   check=claude-code state=<ok|below|unknown> version=<x.y.z|unknown> floor=<x.y.z>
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
#   check=summary-dir state=<ok|absent|unknown> [value=<path>]
#   result=OK setup=<complete|incomplete> open=<check,…|none>
#   result=ERROR reason=bad-args
#
# `open` names the checks that leave setup incomplete: `tools` missing,
# `gh-auth` none, `claude-code` below, `owners` empty, and `roles` unconfigured
# or error. `unknown` is a check that could not be read, and is never open:
# `gh-auth` without `gh`, `claude-code` with no version in `AI_AGENT` and no
# `claude` on PATH that prints one, `roles` and `plugins` without `jq`,
# `plugins` without Claude Code's record of installs, `auto-update` without
# `jq`, at `self=none` or with no entry for the marketplace. `retrospectives`,
# `version-stamp`, `auto-run-spec-reviews`, `auto-start-pr-reviewer`,
# `setup-notice`, the two handoff sizes, `plugins`, `auto-update` and `summary-dir` are never open.
#
# The `claude-code` floor is `dnbg-comforts`' higher one while that plugin is
# installed for the user or for this project, which is `CLAUDE_PROJECT_DIR` or
# else the working directory.
#
# The options are the plugin's own, which reach a hook as
# CLAUDE_PLUGIN_OPTION_* and reach no script an agent runs, so the skill passes
# each from `${user_config.<key>}` in its own text. An option nobody has set
# substitutes nothing there, so a value that is still that placeholder is read
# as unset, as an empty one and an absent flag are. Unset is off for
# `retrospectives`, `version-stamp`, `auto-run-spec-reviews` and
# `auto-start-pr-reviewer` and on for `setup-notice`, which is the session-start notice `hooks/setup-nudge.sh`
# prints while this check's result is `setup=incomplete`. A handoff size is the
# value in force: the option when it is a positive whole number, else the
# default `hooks/lib.sh` falls back to, as `hooks/inject-rules.sh` reads it.
#
# `roles` is `as-role.sh --roles`, whose ERROR reason is passed through.
# `gh-auth` asks `gh` for its stored login with no token in the environment, as
# the resolver reads the operator's, and makes no network call. `plugins` reads
# Claude Code's record of installs at any scope, `plugins/installed_plugins.json`
# under its config directory: `self` is the id of the install this script is
# running from, matched on its path, which `claude plugin configure` takes, and
# `installed` lists which of its marketplace's other plugins are there. A copy
# loaded with `--plugin-dir` is not a recorded install, so its `self` is `none`
# whatever else is installed. `auto-update` is for the marketplace in `self`,
# whose entry it reads from both places the setting is written:
# `plugins/known_marketplaces.json` and `extraKnownMarketplaces` in the user's
# `settings.json`. It is `on` when either entry has `autoUpdate` true, unless
# `DISABLE_AUTOUPDATER` is set without `FORCE_AUTOUPDATE_PLUGINS=1`, which stops
# plugin updates whatever the entries say. `summary-dir` is where
# `dnbg-agent-summaries` writes, `absent` when that plugin is not installed: its
# `summary_dir` option from the user's `settings.json` where that holds a value
# its skill accepts, else `agent-summaries/` under its `data_dir` option held to
# the same rule, else under the `data_dir` default its installed manifest states,
# else that manifest's `summary_dir` default, which a release before `data_dir`
# states instead.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=../hooks/lib.sh
. "$HERE/../hooks/lib.sh"

TOOLS="jq git gh python3 openssl curl"
SIBLING_PLUGINS="dnbg-practices dnbg-work-summary dnbg-agent-summaries"
# The floors docs/requirements.md states; tests/coupling.bats holds them equal.
CLAUDE_CODE_FLOOR=2.1.207
COMFORTS_FLOOR=2.1.299

OWNERS=""; RETROSPECTIVES=""; VERSION_STAMP=""; AUTO_RUN_SPEC_REVIEWS=""; AUTO_START_PR_REVIEWER=""; SETUP_NOTICE=""
MAIN_SESSION_HANDOFF_SIZE=""; DISPATCHED_HANDOFF_SIZE=""
for arg in "$@"; do
  case "$arg" in
    --owners=*) OWNERS="${arg#*=}" ;;
    --retrospectives=*) RETROSPECTIVES="${arg#*=}" ;;
    --version-stamp=*) VERSION_STAMP="${arg#*=}" ;;
    --auto-run-spec-reviews=*) AUTO_RUN_SPEC_REVIEWS="${arg#*=}" ;;
    --auto-start-pr-reviewer=*) AUTO_START_PR_REVIEWER="${arg#*=}" ;;
    --setup-notice=*) SETUP_NOTICE="${arg#*=}" ;;
    --main-session-handoff-size=*) MAIN_SESSION_HANDOFF_SIZE="${arg#*=}" ;;
    --dispatched-handoff-size=*) DISPATCHED_HANDOFF_SIZE="${arg#*=}" ;;
    *) echo "result=ERROR reason=bad-args"; exit 0 ;;
  esac
done

# shellcheck disable=SC2016  # the placeholder is matched as literal text
unset_if_placeholder() {  # <value>
  case "$1" in '${user_config.'*) ;; *) printf '%s' "$1" ;; esac
}

on_or_off() {  # <value>
  case "$(unset_if_placeholder "$1")" in [Tt][Rr][Uu][Ee]) echo on ;; *) echo off ;; esac
}

on_unless_false() {  # <value>
  case "$(unset_if_placeholder "$1")" in [Ff][Aa][Ll][Ss][Ee]) echo off ;; *) echo on ;; esac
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

# The client running this names its own version in `AI_AGENT`, as
# `claude-code_2-1-311_<kind>` (read from v2.1.197's bundle, observed in a hook
# on v2.1.311). A `claude` on PATH can be a different install, so it is only the
# fallback.
VERSION=""
if [[ "${AI_AGENT:-}" =~ ^claude-code_([0-9]+)-([0-9]+)-([0-9]+)_ ]]; then
  VERSION="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}.${BASH_REMATCH[3]}"
elif has claude; then
  RAW=$(claude --version 2>/dev/null </dev/null || true)
  [[ "$RAW" =~ ^([0-9]+\.[0-9]+\.[0-9]+) ]] && VERSION="${BASH_REMATCH[1]}"
fi
FLOOR=$CLAUDE_CODE_FLOOR
if has jq && jq -e --arg p "${CLAUDE_PROJECT_DIR:-$PWD}" '
    any(.plugins | to_entries[] | select(.key | startswith("dnbg-comforts@")) | .value[]?;
        .scope == "user" or .projectPath == $p)' "$RECORD" >/dev/null 2>&1; then
  FLOOR=$COMFORTS_FLOOR
fi
if [ -z "$VERSION" ]; then
  echo "check=claude-code state=unknown version=unknown floor=$FLOOR"
elif version_at_least "$VERSION" "$FLOOR"; then
  echo "check=claude-code state=ok version=$VERSION floor=$FLOOR"
else
  echo "check=claude-code state=below version=$VERSION floor=$FLOOR"; open claude-code
fi

# Set means it names an owner: the hooks strip whitespace before matching, and
# commas alone name nobody. `value` is the list as they read it, kept to the
# characters a GitHub login can hold.
OWNERS=$(unset_if_placeholder "$OWNERS")
OWNERS="${OWNERS//[^[:alnum:],_.-]/}"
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

echo "check=retrospectives state=$(on_or_off "$RETROSPECTIVES")"
echo "check=version-stamp state=$(on_or_off "$VERSION_STAMP")"
echo "check=auto-run-spec-reviews state=$(on_or_off "$AUTO_RUN_SPEC_REVIEWS")"
echo "check=auto-start-pr-reviewer state=$(on_or_off "$AUTO_START_PR_REVIEWER")"
echo "check=setup-notice state=$(on_unless_false "$SETUP_NOTICE")"
echo "check=main-session-handoff-size value=$(resolve_handoff_size \
  "$(unset_if_placeholder "$MAIN_SESSION_HANDOFF_SIZE")" "$DEFAULT_MAIN_SESSION_HANDOFF_SIZE")"
echo "check=dispatched-handoff-size value=$(resolve_handoff_size \
  "$(unset_if_placeholder "$DISPATCHED_HANDOFF_SIZE")" "$DEFAULT_DISPATCHED_HANDOFF_SIZE")"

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
SUMMARY_DIR_LINE="check=summary-dir state=unknown"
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

  SUMMARIES_ID=$(grep -m1 '^dnbg-agent-summaries@' <<<"$KEYS" || true)
  if [ -z "$SUMMARIES_ID" ]; then
    SUMMARY_DIR_LINE="check=summary-dir state=absent"
  else
    # An option from the user's settings, where it holds a value the plugin's own
    # skill accepts.
    summaries_option() {  # <key>
      local value
      value=$(jq -r --arg id "$SUMMARIES_ID" --arg key "$1" \
        '.pluginConfigs[$id].options[$key] // empty' "$CONFIG_DIR/settings.json" 2>/dev/null || true)
      while [ "${value%/}" != "$value" ]; do value="${value%/}"; done
      case "${value#\~}" in
        /?*) case "${value#\~}" in *[!A-Za-z0-9._/-]*) ;; *) printf '%s' "$value" ;; esac ;;
      esac
    }
    SUMMARY_DIR=$(summaries_option summary_dir)
    if [ -z "$SUMMARY_DIR" ]; then
      DATA_DIR=$(summaries_option data_dir)
      if [ -z "$DATA_DIR" ]; then
        while IFS= read -r MANIFEST; do
          SUMMARY_DIR=$(jq -r '
            if .userConfig.data_dir.default then "\(.userConfig.data_dir.default)/agent-summaries"
            else .userConfig.summary_dir.default // empty end' \
            "$MANIFEST/.claude-plugin/plugin.json" 2>/dev/null || true)
          [ -z "$SUMMARY_DIR" ] || break
        done < <(jq -r --arg id "$SUMMARIES_ID" '.plugins[$id][]?.installPath // empty' "$RECORD" 2>/dev/null || true)
      else
        SUMMARY_DIR="$DATA_DIR/agent-summaries"
      fi
    fi
    [ -n "$SUMMARY_DIR" ] && SUMMARY_DIR_LINE="check=summary-dir state=ok value=$SUMMARY_DIR"
  fi
else
  echo "check=plugins state=unknown self=none installed=none"
  echo "check=auto-update state=unknown"
fi
echo "$SUMMARY_DIR_LINE"

if [ -z "$OPEN" ]; then
  echo "result=OK setup=complete open=none"
else
  echo "result=OK setup=incomplete open=$OPEN"
fi
