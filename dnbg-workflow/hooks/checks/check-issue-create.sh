#!/usr/bin/env bash
# Check before a shell call: deny a bare `gh issue create` against a covered
# repo. `issue-workflow` files issues through a script only it names, so a call
# that files one any other way shows the agent never reached that skill's
# filing section, where the self-documenting-issue flow lives. The script's own
# `gh issue create` runs inside it, out of this check's sight.
#
# This message must never name that script: an agent that learns the name here
# could file without loading the skill, which is the step this check enforces.
#
# `gh issue edit` is deliberately unchecked: most edits are small (labels,
# status marks, typo fixes), and blocking them would tax exactly the cheap
# body maintenance the skill's "Maintaining issues" section asks for. Major
# rewrites carry creation-level stakes, but the command line can't tell the
# two apart.
#
# Input and exits are the hook adapters' (adapters/claude.sh): exit 0 allows,
# DNBG_DENY denies with the reason on stdout.

set -e
# shellcheck source=../lib.sh
. "$(dirname "$0")/../lib.sh"

[ "${DNBG_HOOK_CAPABILITY:-}" = shell ] || exit 0

# Joined here as well as inside `invokes_command`, so a `--repo` written on a
# continuation line is still in the segment searched below.
CMD=$(join_line_continuations "${DNBG_HOOK_COMMAND:-}")

# The phrase has to be a command, not a mention of one (`invokes_command` in
# lib.sh): a false positive blocks real work. The resolver is invoked by a path
# that is usually quoted, so `as-role.sh` is the word kept from masking.
invokes_command "$CMD" as-role.sh 'gh +issue +create\b' || exit 0

# Target comes from --repo/-R if present, else the calling directory's origin.
#
# Search only from the `gh issue create` onward. Scanning the whole command
# string lets an unrelated earlier flag decide the verdict — in
# `gh pr list --repo other/x && gh issue create --title y` the first --repo
# belongs to a different command entirely. The fallback below is belt-and-braces
# only: the grep above already proved the phrase is present, so an empty segment
# should be unreachable.
SEGMENT=$(printf '%s' "$CMD" | grep -oE '\bgh +issue +create\b.*' | head -1)
[ -n "$SEGMENT" ] || SEGMENT="$CMD"

# `tr -d` strips quotes: the `[^ ]+` above captures them, and `--repo "own/rep"`
# is an entirely ordinary way to write the flag. Left in, the quote characters
# make the owner comparison fail and the check allows what it should deny.
# GitHub logins and repo names contain no quotes, so removing them cannot
# corrupt a legitimate value.
REPO_FLAG=$(printf '%s' "$SEGMENT" | grep -oE '(--repo|-R)[= ]+[^ ]+' | head -1 \
  | sed -E 's/^(--repo|-R)[= ]+//' | tr -d "\"'")
if [ -n "$REPO_FLAG" ]; then
  owner_is_covered "$(owner_from_repo_spec "$REPO_FLAG")" || exit 0
else
  [ -n "${DNBG_HOOK_CWD:-}" ] || exit 0
  ORIGIN=$(git -C "$DNBG_HOOK_CWD" remote get-url origin 2>/dev/null) || exit 0
  remote_is_covered "$ORIGIN" || exit 0
fi

cat <<'EOF'
BLOCKED by dnbg-workflow:check-issue-create — `gh issue create` against a
covered repo. Nothing in this call ran.

Issues are handoffs: the resolver reads the body cold, so the body must carry
the proposed approach, acceptance criteria, and labeled cross-references.

Load the issue-workflow skill (dnbg-workflow:issue-workflow) and file the issue
the way its filing section says.
EOF
exit "$DNBG_DENY"
