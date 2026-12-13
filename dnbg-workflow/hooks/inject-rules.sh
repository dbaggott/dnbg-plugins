#!/usr/bin/env bash
# SessionStart hook: emit the always-on rules into the session's context. The
# output is captured by Claude Code and prepended to the system prompt, so
# anything in always-on-rules.md behaves the same as text in CLAUDE.md — applied
# unconditionally to every response *of the main loop*.
#
# It reaches the main loop and nothing else: a subagent spawned from this session
# never sees this hook's output. `inject-rules-subagent.sh` covers that gap on
# the `SubagentStart` event; `docs/maintainers.md` records the measurement.
#
# The rules themselves live in rules-payload.sh, shared with that hook. What is
# left here is the dependency preflight, which is deliberately *not* shared: it
# is operator-facing ("install jq"), it is answered once per session rather than
# once per spawn, and a subagent can act on none of it.
#
# Before anything reads an option, it makes the changes a session start owes
# (`options-admin.sh`'s `session_start_notices`: the directory moves and the
# import), so the rules below are told what the import wrote. Here, on every
# SessionStart, rather than in a hook of their own: hooks on one event run in
# parallel, so a separate one could import after these rules were read. When
# there is something to tell the user, the output becomes JSON, carrying those
# lines as a `systemMessage` and the rules as `additionalContext` (both
# observed on v2.1.332); otherwise it stays the plain text it always was.

set -u
# shellcheck source=./lib.sh
. "$(dirname "$0")/lib.sh"
# shellcheck source=../scripts/options-admin.sh
. "$(dirname "$0")/../scripts/options-admin.sh"

NOTICES=$(session_start_notices)
load_options_file

context() {
"$(dirname "$0")/rules-payload.sh"

# --- spec reviews without asking ---------------------------------------------
#
# Here and not in rules-payload.sh, because that payload also reaches every
# subagent, and its overrides note wins over the skills: there this line would
# have each dispatched agent spawn spec reviewers of its own. A subagent keeps
# the skills' default instead. It rides with the rules file, as the payload does,
# so a broken install stays silent.
option_on auto_run_spec_reviews && [ -f "${CLAUDE_PLUGIN_ROOT:-}/always-on-rules.md" ] && cat <<'EOF'

## dnbg-workflow: spec reviews run without asking

`auto_run_spec_reviews` is on for this main session only: an agent spawned
from it, a fork included, keeps the skills' default. `issue-workflow`'s
`references/filing.md` and `references/spec-review-rounds.md` say which
questions that answers.
EOF

# --- the PR reviewer started without asking ------------------------------------
#
# Here for the same reason: a dispatched author's reviewer is its dispatcher's to
# start.
option_on auto_start_pr_reviewer && [ -f "${CLAUDE_PLUGIN_ROOT:-}/always-on-rules.md" ] && cat <<'EOF'

## dnbg-workflow: sending a PR to review starts its reviewer

`auto_start_pr_reviewer` is on for this main session only: an agent spawned
from it, a fork included, starts no reviewer. `git-workflow`'s "After opening a
draft PR" says what it changes.
EOF

# --- handoff sizes -------------------------------------------------------------
#
# Here and not in rules-payload.sh, for a narrower reason than the note above:
# both readers run in the main session, a main-session implementer and the
# orchestrator measuring a dispatched author, so a subagent has no use for
# either value. Silent while both are at their defaults, which the skill text
# states.
MAIN_HANDOFF=$(option main_session_handoff_size)
DISPATCHED_HANDOFF=$(option dispatched_handoff_size)
if { [ "$MAIN_HANDOFF" != "$(option_default main_session_handoff_size)" ] ||
     [ "$DISPATCHED_HANDOFF" != "$(option_default dispatched_handoff_size)" ]; } &&
   [ -f "${CLAUDE_PLUGIN_ROOT:-}/always-on-rules.md" ]; then
  cat <<EOF

## dnbg-workflow: handoff sizes

These win over the ones \`git-workflow\`'s "Handing off at ready" spells out:
the **main-session handoff size** is $MAIN_HANDOFF tokens, and the
**dispatched handoff size** is $DISPATCHED_HANDOFF tokens.
EOF
fi

# --- dependency preflight ----------------------------------------------------
#
# The blocking hooks need binaries this session may not have, and when one is
# absent they do not block — they fail *open*, leaving the gates inert while
# every skill still tells the agent they are live.
#
# `SessionStart` is the one event where a single message reaches both audiences:
# its stdout "is added as context that Claude can see and act on" and shows in
# the transcript, whereas a `PreToolUse` hook aborting on a missing binary exits
# non-zero and non-2, which the docs class as a non-blocking error — the action
# proceeds, the human gets a `hook error` notice naming the missing binary, and
# Claude never sees it at all. Hence stdout here, not stderr: stderr from a hook
# that exits 0 goes to the debug log only and is seen by nobody.
#
# Deliberately *not* fixed by making the gates fail closed. A gate learns which
# repo an edit targets by parsing its payload, so with no parser it cannot tell
# a covered repo from any other — "fail closed" could then only mean blocking
# every edit on the machine, in projects the operator never listed. See the
# `docs/requirements.md`.

# Reported per binary rather than as one list: what each absence disables
# differs, and a message that conflates them is not actionable.
for bin in jq git; do
  command -v "$bin" >/dev/null 2>&1 && continue
  case "$bin" in
    jq)
      cat <<'EOF'

## dnbg-workflow: enforcement is INACTIVE (`jq` is not installed)

Both blocking hooks parse their stdin payload with `jq`, so neither can run.
Edits to tracked files in the main checkout of a covered repo are **not** being
blocked, and `gh issue create` is **not** being gated. The PR and merge watchers
cannot run either. **Subagents spawned this session do not receive the rules
above** — `inject-rules-subagent.sh` builds its payload with `jq` too — so state
the worktree and full-URL rules in the prompt of any subagent you delegate to.
The dnbg options file cannot be read either, so every option is at its default
unless a `DNBG_WORKFLOW_<KEY>` variable sets it. Treat the worktree and issue
flows as advisory this session and follow them from the skills directly.
Install `jq` to restore all of it.
EOF
      ;;
    git)
      cat <<'EOF'

## dnbg-workflow: enforcement is DEGRADED (`git` is not installed)

`check-worktree.sh` resolves the edited path to a repository with `git`, so
without it that gate never fires: edits to tracked files in the main checkout of
a covered repo are **not** being blocked.
EOF
      # Only true while `jq` is present, so it is only printed then. Without a
      # parser, `check-issue-create.sh` aborts at its first `jq` call — before
      # it ever reaches the `--repo` extraction — and gates nothing at all.
      # Printed unconditionally, this sentence would contradict the INACTIVE
      # block above it whenever both binaries are absent: injected context
      # telling the agent a gate is live while it is inert, which is the exact
      # failure this preflight exists to remove.
      command -v jq >/dev/null 2>&1 && cat <<'EOF'
`check-issue-create.sh` does still gate a `gh issue create` that names its
target with `--repo`, but cannot judge one that relies on the working directory.
EOF
      cat <<'EOF'
Install `git` to restore enforcement.
EOF
      ;;
  esac
done

# Separate from the block above: `gh` affects what the skills can do, not what
# the hooks enforce, so conflating the two would misstate both.
command -v gh >/dev/null 2>&1 || cat <<'EOF'

## dnbg-workflow: `gh` is not installed

Every workflow skill drives the GitHub CLI for its PR, issue, and review
operations, so they cannot run without it. Install it from https://cli.github.com
and authenticate with `gh auth login`.
EOF
}

if [ -z "$NOTICES" ]; then
  context
else
  printf '{"systemMessage":"%s","hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":%s}}\n' \
    "$(system_message_text "$NOTICES")" "$(json_string "$(context)")"
fi
exit 0
