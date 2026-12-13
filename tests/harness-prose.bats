#!/usr/bin/env bats
#
# What the harness interface asks of the prose: sizes every harness loads whole,
# capability names instead of Claude's tools, and a filing script only
# issue-workflow names.

ROOT="${BATS_TEST_DIRNAME}/.."
WORKFLOW="$ROOT/dnbg-workflow"

# agy loads only the first 24,000 bytes of a SKILL.md.
@test "every SKILL.md is under 24,000 bytes" {
  local f size bad=0
  for f in "$ROOT"/dnbg-*/skills/*/SKILL.md; do
    size=$(wc -c < "$f" | tr -d ' ')
    [ "$size" -lt 24000 ] || { echo "${f#"$ROOT"/}: $size bytes"; bad=1; }
  done
  [ "$bad" = 0 ]
}

# The main session's payload, the larger of the two: rules, capability block,
# and every note the options can add, here with every option set.
payload() {  # <env assignments…>
  env -i PATH="$PATH" HOME="$BATS_TEST_TMPDIR/home" XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg" \
    CLAUDE_PLUGIN_ROOT="$WORKFLOW" "$@" "$WORKFLOW/hooks/inject-rules.sh"
}

@test "the always-on payload with every option set is under 24,000 bytes" {
  mkdir -p "$BATS_TEST_TMPDIR/home"
  local valid invalid
  valid=$(payload DNBG_WORKFLOW_OWNERS=a-long-owner-name,another-owner,a-third-owner \
    DNBG_WORKFLOW_WORKTREE_PATH=some/longer/worktree/root DNBG_WORKFLOW_CLAIM_LABEL=assigned:a-longer-claim-label \
    DNBG_WORKFLOW_DATA_DIR=/some/long/data/dir DNBG_WORKFLOW_RETROSPECTIVE_DIR=/some/long/retro/dir \
    DNBG_WORKFLOW_FINDINGS_DIR=/some/long/findings/dir DNBG_WORKFLOW_RETROSPECTIVES=true \
    DNBG_WORKFLOW_VERSION_STAMP=true DNBG_WORKFLOW_AUTO_RUN_SPEC_REVIEWS=true \
    DNBG_WORKFLOW_AUTO_START_PR_REVIEWER=true DNBG_WORKFLOW_SETUP_NOTICE=false \
    DNBG_WORKFLOW_MAIN_SESSION_HANDOFF_SIZE=300000 DNBG_WORKFLOW_DISPATCHED_HANDOFF_SIZE=100000)
  invalid=$(payload DNBG_WORKFLOW_OWNERS='bad owner!' DNBG_WORKFLOW_WORKTREE_PATH=/abs \
    DNBG_WORKFLOW_CLAIM_LABEL=nope DNBG_WORKFLOW_DATA_DIR=../x DNBG_WORKFLOW_RETROSPECTIVE_DIR=../y \
    DNBG_WORKFLOW_FINDINGS_DIR=../z)
  [[ "$valid" == *"## Capabilities on this harness: Claude Code"* ]]
  [[ "$valid" == *"configuration overrides"* ]]
  [[ "$invalid" == *"INVALID configuration"* ]]
  echo "valid=${#valid} invalid=${#invalid}"
  [ "$(printf '%s' "$valid" | wc -c)" -lt 24000 ]
  [ "$(printf '%s' "$invalid" | wc -c)" -lt 24000 ]
}

@test "the payload carries this harness's capability block, after the rules" {
  run env -i PATH="$PATH" HOME="$BATS_TEST_TMPDIR" CLAUDE_PLUGIN_ROOT="$WORKFLOW" \
    "$WORKFLOW/hooks/rules-payload.sh"
  [[ "$output" == *"$(cat "$WORKFLOW/capabilities/claude.md")"* ]]
}

# Skill prose and the rules name capabilities. The tools stay only in Claude's
# capability block, and in the evals and tests, which drive Claude itself.
@test "no skill prose or always-on rule names AskUserQuestion, PushNotification or /clear" {
  run git -C "$ROOT" grep -n -E 'AskUserQuestion|PushNotification|/clear\b' -- \
    'dnbg-*/skills/*' 'dnbg-workflow/always-on-rules.md'
  [ -z "$output" ] || { echo "$output"; false; }
}

# The filing script's name is learned only from issue-workflow's filing
# section, so nothing else an agent is pointed to may name it.
@test "only issue-workflow names the filing script" {
  run git -C "$ROOT" grep -l 'file-issue' -- 'dnbg-*/skills/*' 'dnbg-*/agents/*' \
    'dnbg-workflow/hooks/*' 'dnbg-workflow/always-on-rules.md' 'dnbg-workflow/capabilities/*' \
    ':!dnbg-workflow/skills/issue-workflow/*'
  [ -z "$output" ] || { echo "$output"; false; }
  run env -i PATH="$PATH" HOME="$BATS_TEST_TMPDIR" CLAUDE_PLUGIN_ROOT="$WORKFLOW" \
    DNBG_WORKFLOW_VERSION_STAMP=true DNBG_WORKFLOW_RETROSPECTIVES=true "$WORKFLOW/hooks/inject-rules.sh"
  [[ "$output" != *file-issue* ]]
  run git -C "$ROOT" grep -l 'file-issue\.sh' -- 'dnbg-workflow/skills/issue-workflow/*'
  [ -n "$output" ]
}
