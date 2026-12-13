#!/usr/bin/env bash
# Files a GitHub issue as a role. `issue-workflow` is the only skill that names
# this script, and check-issue-create denies a `gh issue create` against a
# covered repo that does not come through it.
#
#   file-issue.sh <role> <owner/repo> [gh issue create flags…]
#
# Runs `as-role.sh <role> <owner/repo> -- gh issue create --repo <owner/repo>
# <flags…>`, so its output, stderr line and exit are the resolver's and gh's:
# the new issue's URL on success.
set -euo pipefail

if [ "$#" -lt 2 ] || [ -z "$1" ] || [ -z "$2" ]; then
  echo "usage: file-issue.sh <role> <owner/repo> [gh issue create flags…]" >&2
  exit 2
fi
ROLE=$1 REPO=$2
shift 2
exec "$(dirname "$0")/as-role.sh" "$ROLE" "$REPO" -- gh issue create --repo "$REPO" "$@"
