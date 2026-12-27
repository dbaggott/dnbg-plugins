#!/usr/bin/env bash
# The always-on rules, plus any configuration overrides in force. Executed, not
# sourced, by both hooks that inject context: `inject-rules.sh` on SessionStart
# and `inject-rules-subagent.sh` on SubagentStart.
#
# It lives in its own file because those two hooks must emit the *same* rules. A
# subagent told a different set of rules than its parent is the failure this
# split exists to make impossible — not a coupling test that notices the drift
# afterwards, but one payload with one author.
#
# Keep always-on-rules.md small: every byte here costs tokens on every session
# *and* on every subagent spawn. Most guidance belongs in a skill (loaded on
# demand) instead.

set -u
# shellcheck source=./lib.sh
. "$(dirname "$0")/lib.sh"

# `${CLAUDE_PLUGIN_ROOT:-}` (not bare) keeps `set -u` from aborting if Claude
# Code ever invokes the hook without setting the var. The file-existence guard
# below then silently no-ops on the resulting `/always-on-rules.md` path,
# matching the broken-install behavior the comment promises.
RULES="${CLAUDE_PLUGIN_ROOT:-}/always-on-rules.md"

# Silent no-op if the file is missing (e.g. a broken install) — better to lose
# the rules than to block the session start.
[ -f "$RULES" ] && cat "$RULES"

# --- capability block ----------------------------------------------------------
#
# The skills name capabilities ("ask the operator", "start a watch"); this
# harness's block, and only its, says what each is here. It rides with the
# rules file, so a broken install stays silent.
CAPABILITIES="${CLAUDE_PLUGIN_ROOT:-}/capabilities/$HARNESS.md"
[ -f "$RULES" ] && [ -f "$CAPABILITIES" ] && { echo; cat "$CAPABILITIES"; }

# --- version stamp -----------------------------------------------------------
#
# The version the session is running, so the skills can stamp what they publish
# with it. Nothing else carries it: a transcript records the plugin *name* and
# the Claude Code version, never the plugin's, so without this a review or PR
# cannot be attributed to the prompts that produced it.
#
# Gated on `version_stamp`, and gated here rather than in the three skills
# because this note is the only thing that puts a version in front of them — no
# note leaves them nothing to decide with.
#
# *Where* to stamp lives in the three skills that publish, which are read on
# demand; this file is charged to every session and every subagent spawn. The
# literal format is the exception and stays here: a session that publishes
# without loading one of those skills has been told to stamp and, without it,
# not how — so it invents a format, and analysis reads that as a missing stamp
# in the wrong place. A dozen tokens buys the difference between a gap and a
# wrong answer.
#
# Name and version both read from the manifest, so a vendored copy stamps its
# own identity rather than this one's — emitting `dnbg-workflow` over another
# plugin's version number is the single wrong-attribution shape the stamp exists
# to rule out. One value serves as both the heading and the literal, which is
# also what keeps them from drifting apart.
#
# `jq` rather than a regex over JSON, and silently absent when `jq` is: the rules
# above still inject without it (that path is exercised by inject-rules.bats),
# and a stamp is worth less than the rules it would sit beside.
MANIFEST="${CLAUDE_PLUGIN_ROOT:-}/.claude-plugin/plugin.json"
STAMP=""
if option_on version_stamp && [ -f "$MANIFEST" ] && command -v jq >/dev/null 2>&1; then
  STAMP=$(jq -r 'if .name and .version then "\(.name) \(.version)" else empty end' \
    "$MANIFEST" 2>/dev/null)
fi

[ -n "$STAMP" ] && cat <<EOF

## $STAMP

Stamp what you publish with \`<!-- $STAMP -->\` — \`reviewer\`, \`git-workflow\`,
and \`issue-workflow\` each say where it goes.
EOF

# --- retrospectives off -------------------------------------------------------
#
# Off is the default, not an override, but it is still stated, so an agent
# reads the state rather than inferring it from a missing line. A value the gate
# cannot read is off, as `check-retrospectives.sh` treats it. It rides with the
# rules file, so a broken install stays silent, and comes before any
# configuration note, so it never reads as part of a rejected one.
RETROSPECTIVES_ON=""
option_on retrospectives && RETROSPECTIVES_ON=1

[ -z "$RETROSPECTIVES_ON" ] && [ -f "$RULES" ] && cat <<'EOF'

**Retrospectives are off.** Run no `write-retrospective.sh`; at a close-out,
surface friction as `Friction:` lines per the Off branch of `process-review`'s
`references/retrospective.md`, "When a retrospective is written".
EOF

# --- configuration overrides -------------------------------------------------
#
# The skills state the defaults literally — `.worktrees/`,
# `assigned:agent-session`, `~/.local/share/dnbg-plugins` — so an unconfigured session
# pays nothing for these options and reads the skills as written. When one is
# set, this note is the only thing that says so, where both audiences see it.
#
# Emitted only when something differs from what the skills spell out, so the
# default install pays no tokens for a note with nothing to report — the same
# bar the dependency preflight in inject-rules.sh is held to. That is the
# skills' literal, not the resolver's default: `$XDG_DATA_HOME` moves the default
# data directory away from the path the skills name.

# shellcheck disable=SC2088  # a literal `~`, as the skills spell it
SPELLED_DATA_DIR='~/.local/share/dnbg-plugins'
DEFAULT_WORKTREE_PATH=$(option_default worktree_path)
DEFAULT_CLAIM_LABEL=$(option_default claim_label)

# Each judged in the form `option` judges it (`configured_rejection`), so this
# note and the value in force never disagree.
CONFIGURED_OWNERS=$(normalized_option owners)
CONFIGURED_ISSUES_AS_OPERATOR=$(normalized_option issues_as_operator)
CONFIGURED_WORKTREE_PATH=$(normalized_option worktree_path)
CONFIGURED_CLAIM_LABEL=$(normalized_option claim_label)
CONFIGURED_DATA_DIR=$(normalized_option data_dir)
CONFIGURED_RETROSPECTIVE_DIR=$(normalized_option retrospective_dir)
CONFIGURED_FINDINGS_DIR=$(normalized_option findings_dir)
OWNERS_BAD=$(configured_rejection owners)
ISSUES_AS_OPERATOR_BAD=$(configured_rejection issues_as_operator)
WORKTREE_PATH_BAD=$(configured_rejection worktree_path)
CLAIM_LABEL_BAD=$(configured_rejection claim_label)
DATA_DIR_BAD=$(configured_rejection data_dir)
RETROSPECTIVE_DIR_BAD=$(configured_rejection retrospective_dir)
FINDINGS_DIR_BAD=$(configured_rejection findings_dir)

ISSUES_AS_OPERATOR=$(option issues_as_operator)
WORKTREE_PATH=$(option worktree_path)
CLAIM_LABEL=$(option claim_label)
DATA_DIR=$(option data_dir)
RETROSPECTIVE_DIR=$(option retrospective_dir)
FINDINGS_DIR=$(option findings_dir)

# Rejections first. A reader who sees only the override note below would take the
# default it names as their configuration working, when in fact their value was
# thrown away — so the reason has to arrive before, not after.
if [ -n "$OPTIONS_FILE_UNREADABLE" ] || [ -n "$OWNERS_BAD" ] || [ -n "$ISSUES_AS_OPERATOR_BAD" ] ||
   [ -n "$WORKTREE_PATH_BAD" ] || [ -n "$CLAIM_LABEL_BAD" ] || [ -n "$DATA_DIR_BAD" ] ||
   [ -n "$RETROSPECTIVE_DIR_BAD" ] || [ -n "$FINDINGS_DIR_BAD" ] ; then
  printf '\n## dnbg-workflow: INVALID configuration (ignored)\n\n'
fi

[ -n "$OPTIONS_FILE_UNREADABLE" ] && cat <<EOF
The dnbg options file \`$(options_file)\` is not a JSON object with an object
for each plugin's section, so nothing in it is read: **every dnbg-workflow
option it sets is at its default**, and an \`owners\` set only there covers no
repo. Fix it, or set the options again with $(harness_phrase skill dnbg-workflow:setup md) once it is
removed.
EOF

[ -n "$OWNERS_BAD" ] && cat <<EOF
The configured owners \`$CONFIGURED_OWNERS\` cannot be used: $OWNERS_BAD.
**No repo is covered** until \`owners\` is set again with $(harness_phrase skill dnbg-workflow:setup md).
EOF

[ -n "$ISSUES_AS_OPERATOR_BAD" ] && cat <<EOF
The configured \`issues_as_operator\` \`$CONFIGURED_ISSUES_AS_OPERATOR\` cannot be
used: $ISSUES_AS_OPERATOR_BAD. **No issue can be filed under the operator's login.**
EOF

[ -n "$WORKTREE_PATH_BAD" ] && cat <<EOF
The configured worktree path \`$CONFIGURED_WORKTREE_PATH\` cannot be used:
$WORKTREE_PATH_BAD. Worktrees have to stay inside the repo, where \`.gitignore\`
covers them and \`git-workflow\`'s cleanup steps resolve. **Using
\`$DEFAULT_WORKTREE_PATH\` instead** — set a repo-relative \`worktree_path\` to
change it.
EOF

[ -n "$CLAIM_LABEL_BAD" ] && cat <<EOF
The configured claim label \`$CONFIGURED_CLAIM_LABEL\` cannot be used:
$CLAIM_LABEL_BAD. \`issue-workflow\`'s in-progress check matches the
\`$CLAIM_LABEL_NAMESPACE\` prefix rather than an enumerated list, so a label
outside it makes this plugin's claims invisible to every other claimant and
theirs invisible here — two workers on one issue, which is what the label exists
to prevent. **Using \`$DEFAULT_CLAIM_LABEL\` instead.**
EOF

[ -n "$DATA_DIR_BAD" ] && cat <<EOF
The configured data directory \`$CONFIGURED_DATA_DIR\` cannot be used:
$DATA_DIR_BAD. **Using \`$DATA_DIR\` instead.**
EOF

[ -n "$RETROSPECTIVE_DIR_BAD" ] && cat <<EOF
The configured retrospective directory \`$CONFIGURED_RETROSPECTIVE_DIR\` cannot be
used: $RETROSPECTIVE_DIR_BAD. **Using \`$RETROSPECTIVE_DIR\` instead.**
EOF

[ -n "$FINDINGS_DIR_BAD" ] && cat <<EOF
The configured findings directory \`$CONFIGURED_FINDINGS_DIR\` cannot be used:
$FINDINGS_DIR_BAD. **Using \`$FINDINGS_DIR\` instead.**
EOF

# Compared against the defaults rather than against "was anything set", so an
# operator who configures a knob to the value it already had gets no note. There
# is nothing to override in that case, and a note claiming otherwise would be
# noise the reader has to work out is a no-op.
# `retrospectives` joins as a gate: its default is off, so only on is an
# override. Off is stated above, outside every configuration note.

if [ "$WORKTREE_PATH" != "$DEFAULT_WORKTREE_PATH" ] || [ "$CLAIM_LABEL" != "$DEFAULT_CLAIM_LABEL" ] ||
   [ "$RETROSPECTIVE_DIR" != "$SPELLED_DATA_DIR/retrospectives" ] ||
   [ "$FINDINGS_DIR" != "$SPELLED_DATA_DIR/findings" ] ||
   [ -n "$ISSUES_AS_OPERATOR" ] || [ -n "$RETROSPECTIVES_ON" ]; then
  printf '\n## dnbg-workflow: configuration overrides\n\n'
  printf 'These win over the skills. Where a skill spells out a default below and this note names something else, use what this note says.\n\n'
fi

[ -n "$ISSUES_AS_OPERATOR" ] && cat <<EOF
- **\`$ISSUES_AS_OPERATOR\` has automation that acts only on the operator's own
  issues.** Work meant for it is filed as the operator, per \`issue-workflow\`'s
  \`references/filing.md\`, "Handing work to a project's automation"; any other
  issue there is the author role's, as everywhere.
EOF

[ "$WORKTREE_PATH" != "$DEFAULT_WORKTREE_PATH" ] && cat <<EOF
- **Worktrees live in \`$WORKTREE_PATH/\`**, not the \`$DEFAULT_WORKTREE_PATH/\`
  that \`git-workflow\` and \`reviewer\` spell out. Create them at
  \`$WORKTREE_PATH/<branch-name>\`, remove them from there, and ensure
  \`$WORKTREE_PATH\` is in \`.gitignore\`.
EOF

[ "$CLAIM_LABEL" != "$DEFAULT_CLAIM_LABEL" ] && cat <<EOF
- **The claim label is \`$CLAIM_LABEL\`**, not the \`$DEFAULT_CLAIM_LABEL\` that
  \`issue-workflow\` spells out. Use it in that skill's \`gh label create\` and
  \`gh issue edit\` calls. The check for an *existing* claim is unchanged: it
  matches the whole \`$CLAIM_LABEL_NAMESPACE\` prefix, so it still sees claims
  made under any other name in that namespace.
EOF

[ "$RETROSPECTIVE_DIR" != "$SPELLED_DATA_DIR/retrospectives" ] && cat <<EOF
- **Retrospectives live under \`$RETROSPECTIVE_DIR/\`**, not the
  \`$SPELLED_DATA_DIR/retrospectives/\` that \`process-review\` spells out. Write
  and read them in \`$RETROSPECTIVE_DIR/<owner>/<repo>/\`.
EOF

[ "$FINDINGS_DIR" != "$SPELLED_DATA_DIR/findings" ] && cat <<EOF
- **Findings entries live under \`$FINDINGS_DIR/\`**, not the
  \`$SPELLED_DATA_DIR/findings/\` that \`findings-review\` spells out. Write and read
  them in \`$FINDINGS_DIR/<owner>/<repo>/\`.
EOF

[ -n "$RETROSPECTIVES_ON" ] && cat <<EOF
- **Retrospectives are on**, not the off that \`process-review\`'s
  \`references/retrospective.md\` spells out. Every close-out writes its
  retrospective file, and handles friction in the report, as the prompt that
  \`write-retrospective.sh --begin\` prints says.
EOF

exit 0
