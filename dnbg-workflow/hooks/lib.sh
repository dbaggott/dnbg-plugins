#!/usr/bin/env bash
# Shared helpers for the enforcement hooks. Sourced, never executed.
#
# Both blocking hooks answer the same question — "is this repo one the operator
# asked me to enforce on?" — from two different inputs (a git remote, a `gh
# --repo` argument), so the owner match lives here rather than in each script.
#
# Every option, its source and its default are scripts/options.sh's.
# shellcheck source=../scripts/options.sh
. "$(dirname "${BASH_SOURCE[0]}")/../scripts/options.sh"
# shellcheck source=../scripts/lib-harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../scripts/lib-harness.sh"

# The layered strips below are fragile. If another fix is needed, stop patching
# and parse the URL once into (scheme, user, host, port, path), then answer both
# questions from the parts.
#
# Owner segment of a git remote URL. Handles the forms git emits:
#   git@github.com:owner/repo.git
#   https://github.com/owner/repo.git
#   ssh://git@github.com/owner/repo.git
#   ssh://git@github.com:22/owner/repo.git   (explicit port)
#
# The optional `(:[0-9]+)?` is what makes the port form work. Without it the
# host strip consumes `github.com:` and leaves `22/owner/repo`, so the port
# becomes the owner — a legitimately covered repo then reads as uncovered and
# silently loses its gate. Restricted to digits so it cannot eat the `owner`
# in the scp-style `github.com:owner/repo`, where the same colon separates a
# host from a path rather than from a port.
owner_from_remote() {
  printf '%s\n' "${1:-}" \
    | sed -E 's#\.git$##; s#^[a-zA-Z+]+://##; s#^[^/@]+@##; s#^[^/:]+(:[0-9]+)?[:/]##; s#/.*$##'
}

# Host segment of the same URL. Everything before the first `:` or `/` once the
# scheme and any `user@` are gone; empty for a local path, which has no host and
# is therefore never covered.
#
# Lowercased, because hostnames are case-insensitive by DNS and git stores a
# remote URL exactly as it was typed — it never normalises the host. Without
# this, a perfectly ordinary `git@GitHub.com:owner/repo.git` fails the
# `github.com` comparison below and the gate silently does not fire on a repo
# the operator explicitly listed. Normalising here rather than at the comparison
# keeps it true for any future caller.
host_from_remote() {
  printf '%s\n' "${1:-}" \
    | sed -E 's#^[a-zA-Z+]+://##; s#^[^/@]+@##; s#[:/].*$##' \
    | tr '[:upper:]' '[:lower:]'
}

# Owner segment of a `gh --repo` argument, which is either `owner/repo` or a
# full URL. Kept separate from owner_from_remote: `owner/repo` has no host to
# strip, so the remote parser would strip the owner itself.
owner_from_repo_spec() {
  printf '%s\n' "${1:-}" \
    | sed -E 's#^[a-z+]+://[^/]+/##; s#^github\.com/##; s#/.*$##'
}

# Is this owner in the operator's `owners` option?
#
# An unset or empty list means no repo is covered, so a fresh install blocks
# nothing until the operator opts in. Failing open is the right default for a
# hook that can halt an edit: someone who installed this for the skills should
# not discover the option by having their work blocked.
# Matching is case-insensitive (GitHub logins are). Comparing comma-wrapped
# strings rather than splitting the list keeps this correct under any shell —
# unquoted word splitting is a bash behavior zsh does not share, and a sourced
# helper should not depend on it.
owner_is_covered() {
  local owner list
  owner=$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')
  list=$(option owners)
  [ -n "$owner" ] && [ -n "$list" ] || return 1

  case ",${list}," in
    *",${owner},"*) return 0 ;;
  esac
  return 1
}

# Is this remote a repo the operator asked to enforce on? Both the host and the
# owner have to match, and this exists so that no *remote* is judged on its owner
# alone — a `git remote get-url` result has a host, so the host is always part of
# the question.
#
# `gh --repo` arguments are the deliberate exception and still go through
# `owner_is_covered` directly: `owner/repo` carries no host, and `gh` is GitHub
# by definition, so there is nothing to check.
#
# The host check is not pedantry. Without it the owner parser happily reports
# `acme-corp` for `gitlab.com/acme-corp/api`, so listing a GitHub org silently
# gates a same-named org on another host — where the hooks would block edits
# while every skill instructs the agent to run `gh` commands that cannot work
# there. A half-working state is worse than either extreme.
#
# GitHub Enterprise (`github.mycorp.com`) is deliberately *not* covered. That is
# the safe direction to be wrong in — under-enforcing rather than mis-enforcing —
# and the skills' `gh` usage has never been audited against Enterprise anyway.
remote_is_covered() {
  [ "$(host_from_remote "${1:-}")" = "github.com" ] || return 1
  owner_is_covered "$(owner_from_remote "${1:-}")"
}

# The text of a `systemMessage`, ready to sit between the quotes of a JSON
# string: <lines>, one a line, escaped. Claude Code prints the message in grey,
# which is easy to read past, and passes ANSI colour through to the terminal
# (observed on v2.1.311). Only the terminal client is known to render it, so
# every other entry point gets plain text.
system_message_text() {  # <lines>
  local msg
  msg=$(json_string "$1")
  msg=${msg#\"}; msg=${msg%\"}
  if [ "${CLAUDE_CODE_ENTRYPOINT:-}" = cli ] && [ -z "${NO_COLOR:-}" ]; then
    msg="\\u001b[1;33m$msg\\u001b[0m"
  fi
  printf '%s' "$msg"
}

# --- matching a command, not a mention of one --------------------------------
#
# A Bash hook that gates a command has to tell an invocation from text that
# names it: the commands most likely to name a gated one are the commit
# messages, review bodies and issue text written while working on these
# plugins. Two narrowings, because neither covers the other:
#
#   MASK QUOTED SPANS: text inside "…" or '…' is an argument, so a mention there
#   is data. Handles `-m "document the gh issue create gate"`.
#
#   REQUIRE COMMAND POSITION: start of a line, or after a separator. A heredoc
#   body is not quoted, and heredocs are how commit messages and PR bodies are
#   written, so masking alone leaves the common case matching. Prose names a
#   command mid-sentence; an invocation starts one.
#
# Residual, accepted: a heredoc body is unquoted text, so a line there that
# begins with the command, or names it bare right after a `;`, `&`, `|` or `(`
# mid-sentence, still matches and blocks. A name in backticks does not.

# <command> with every backslash-newline joined to a space. Each match is
# line-based, so an unjoined continuation splits an invocation in two and both
# halves fail open. A bare newline is left alone: that one separates commands.
join_line_continuations() {  # <command>
  printf '%s' "${1//\\$'\n'/ }"
}

# What may stand between a command position and the command itself. An
# invocation is routinely prefixed (`VAR=x cmd`, `env -u GH_TOKEN cmd`, and
# every role's write as `as-role.sh <role> <repo> -- cmd`), and anchoring
# straight to the command un-gates all of those. The resolver's role and repo
# may have been quoted, hence the allowance for them having been masked away.
COMMAND_PREFIX_RE='(([A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*|command|time|sudo|env([[:space:]]+(-[^[:space:]]+|[A-Z_][A-Z0-9_]*))*|[^[:space:];&|()]*as-role\.sh([[:space:]]+[^[:space:]]+){0,2}[[:space:]]+--)[[:space:]]+)*'

# Does <command> invoke <command-re> (an ERE), rather than mention it?
#
# <keep> is the word a quoted span may end in and still count: a script run by
# a quoted path, as the skills run theirs, survives masking as that bare word
# instead of vanishing with every other quoted span, so it can still sit in
# command position. `as-role.sh` is always kept too, since the prefix needs it.
invokes_command() {  # <command> <keep> <command-re>
  local keep_re=${2//./\\.}
  join_line_continuations "$1" \
    | sed -E "s/\"[^\"]*${keep_re}\"/$2/g; s/'[^']*${keep_re}'/$2/g" \
    | sed -E "s/\"[^\"]*as-role\\.sh\"/as-role.sh/g; s/'[^']*as-role\\.sh'/as-role.sh/g" \
    | sed -E "s/\"[^\"]*\"/ /g; s/'[^']*'/ /g" \
    | grep -qE "(^|[;&|(])[[:space:]]*${COMMAND_PREFIX_RE}$3"
}
