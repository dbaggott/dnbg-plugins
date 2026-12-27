#!/usr/bin/env bash
# Files a GitHub issue as a role. `issue-workflow` is the only skill that names
# this script, and check-issue-create denies a `gh issue create` against a
# covered repo that does not come through it.
#
#   file-issue.sh <role>|operator <owner/repo> [gh issue create flags…]
#
# Runs `as-role.sh <role> <owner/repo> -- gh issue create --repo <owner/repo>
# <flags…>`, so its output, stderr line and exit are the resolver's and gh's:
# the new issue's URL on success.
#
# `operator` files under the operator's own login, for a project whose
# automation acts only on what its owner opens, and only in a repo the
# `issues_as_operator` option lists. The resolver has no such path, since a
# configured role never falls back to the operator there, so this script takes
# it, with the resolver's checks and the same stderr line under its own name. A
# failure to file exits 125 after `file-issue.sh: result=ERROR reason=<reason>`:
# not-listed, operator-auth, or a reason of harness_hooks_live's.
set -euo pipefail

if [ "$#" -lt 2 ] || [ -z "$1" ] || [ -z "$2" ]; then
  echo "usage: file-issue.sh <role>|operator <owner/repo> [gh issue create flags…]" >&2
  exit 2
fi
HERE="$(cd "$(dirname "$0")" && pwd)"
ROLE=$1 REPO=$2
shift 2

if [ "$ROLE" != operator ]; then
  exec "$HERE/as-role.sh" "$ROLE" "$REPO" -- gh issue create --repo "$REPO" "$@"
fi

refuse() {  # <reason> <detail>
  printf 'file-issue.sh: result=ERROR reason=%s\n%s\n' "$1" "$2" >&2
  exit 125
}
# shellcheck source=./options.sh
. "$HERE/options.sh"
refusal_notes issues_as_operator
may_file_as_operator "$REPO" || refuse not-listed "the issues_as_operator option does not list $REPO, so no issue there is filed under your own login."
# shellcheck source=./lib-harness.sh
. "$HERE/lib-harness.sh"
LIVE=$(harness_hooks_live) || refuse "${LIVE%%$'\n'*}" "${LIVE#*$'\n'}"
LOGIN=$("$HERE/as-role.sh" --operator "$REPO" 2>/dev/null | sed -n 's/^result=OK login=\([^ ]*\).*/\1/p')
[ -n "$LOGIN" ] || refuse operator-auth "could not read your own login under your own forge auth (is \`gh auth status\` healthy?)"
echo "file-issue.sh: result=OK as=$LOGIN" >&2
unset GH_TOKEN GITHUB_TOKEN
# The last --repo is the one gh takes, so the checked one goes last.
exec gh issue create "$@" --repo "$REPO"
