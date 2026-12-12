#!/usr/bin/env bats
#
# The tool list that check-worktree.sh gates lives in three places, and its own
# comment says a tool missing from any of them is editable in the main checkout
# without the gate firing. That is a silent, security-relevant failure with no
# other check on it — this is the check.

ROOT="${BATS_TEST_DIRNAME}/.."

# The heading of the always-on rule that states the gate. The tool enumeration is
# read from this section alone, so a slash-run anywhere else in the file — a
# future rule mentioning GitHub/GitLab, say — can never be read as a tool list.
GATE_SECTION='All file changes in a covered repo go through a PR'

# The three extractors. Each takes its file as an argument rather than reading a
# fixed path, so the same code that checks the real files is what the induced
# failures below run against — a check that can only be pointed at the passing
# case is a check nobody has seen fail.

# check-worktree.sh's `case` — the set the script itself acts on.
case_tools() {  # <check-worktree.sh>
  sed -n 's/^  \(\([A-Za-z]*|\)*[A-Za-z]*\)) ;;$/\1/p' "$1" | tr '|' '\n' | sort -u
}

# hooks.json — the set Claude Code actually invokes the hook for. A tool here but
# not in the case is a wasted invocation; a tool in the case but not here never
# reaches the script at all.
matcher_tools() {  # <hooks.json>
  jq -r '.hooks.PreToolUse[] | select(.hooks[].command | test("check-worktree")) | .matcher' "$1" \
    | tr '|' '\n' | sort -u
}

# always-on-rules.md — what the agent reads. It is prose, so the enumeration is
# taken from the one construct in the gate section that enumerates: the
# slash-delimited run of capitalised names ("Edit/Write/NotebookEdit"). That run
# is the convention, and it costs the rules file nothing — the prose already
# wrote the list that way. A tool claimed gated in free prose *outside* the run
# is not seen here; the run is the enumeration.
rules_tools() {  # <always-on-rules.md>
  # awk rather than a sed range: a `/^## x/,/^## /` range ends *inclusive* of the
  # next heading, so a future heading that itself carried a slash-run would be
  # read as part of the gate enumeration. This stops before it.
  awk -v h="## $GATE_SECTION" '$0 == h { inside = 1; next } /^## / { inside = 0 } inside' "$1" \
    | grep -oE '[A-Z][A-Za-z]+(/[A-Z][A-Za-z]+)+' | tr '/' '\n' | sort -u
}

# Set equality in both directions, which is the whole point: containment in the
# case→rules direction alone misses the case check-worktree.sh:15-18 actually
# warns about — a tool the rules tell the agent is gated while neither the case
# nor the matcher gates it. Equality also makes the substring accident
# structurally impossible, where a per-tool `grep` for `Edit` matched inside
# `NotebookEdit` and passed on a rules file that never named `Edit`.
gate_agrees() {  # <always-on-rules.md> <check-worktree.sh> <hooks.json>
  local from_rules from_case from_matcher
  from_rules=$(rules_tools "$1")
  from_case=$(case_tools "$2")
  from_matcher=$(matcher_tools "$3")

  [ -n "$from_case" ] || { echo "no gated tools found in the case"; return 1; }
  [ "$from_case" = "$from_matcher" ] || {
    echo "the case and the hooks.json matcher disagree:"
    echo "  case:    $(echo "$from_case" | tr '\n' ' ')"
    echo "  matcher: $(echo "$from_matcher" | tr '\n' ' ')"
    return 1
  }
  [ "$from_case" = "$from_rules" ] || {
    echo "the case and always-on-rules.md disagree:"
    echo "  case:  $(echo "$from_case" | tr '\n' ' ')"
    echo "  rules: $(echo "$from_rules" | tr '\n' ' ')"
    echo "the rules must name the gated tools as one slash-delimited run"
    echo "(Edit/Write/NotebookEdit) under '## $GATE_SECTION'"
    return 1
  }
}

# A rules file in the shape the extractor expects, with the tool run substituted.
# The decoy run in the first section is load-bearing, but only through the
# positive test below: the two negative tests assert a mismatch, and a decoy
# leaking in through an unscoped extractor only deepens a mismatch they were
# going to see anyway. It takes a fixture that is supposed to *agree* for the
# stray tools to break something.
fixture_rules() {  # <slash-delimited tool run>
  cat > "$BATS_TEST_TMPDIR/rules.md" <<EOF
## No flattery

Not the gate section, and it names Read/Glob to prove the scan ignores it.

## $GATE_SECTION

Any edit to a tracked file goes through a worktree + draft PR. Load the
\`dnbg-workflow:git-workflow\` skill before the first
$1 call so the worktree/PR flow is in context.

## Reference issues and PRs by full URL

Nothing to enumerate here either.
EOF
  echo "$BATS_TEST_TMPDIR/rules.md"
}

@test "the gated tool list agrees across the case, the matcher, and the rules" {
  run gate_agrees "$ROOT/dnbg-workflow/always-on-rules.md" \
    "$ROOT/dnbg-workflow/hooks/check-worktree.sh" \
    "$ROOT/dnbg-workflow/hooks/hooks.json"
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "a rules file naming exactly the gated set agrees, decoys and all" {
  # The only one of these fixtures that is supposed to pass, and so the only one
  # that pins the section scoping: drop the scoping and the decoy `Read/Glob` in
  # the fixture's first section joins the enumeration, which makes this fail.
  # It is also the only direction that catches rules_tools returning too little.
  run gate_agrees "$(fixture_rules 'Edit/Write/NotebookEdit')" \
    "$ROOT/dnbg-workflow/hooks/check-worktree.sh" \
    "$ROOT/dnbg-workflow/hooks/hooks.json"
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "a rules file naming NotebookEdit but not Edit is caught" {
  # The substring accident, induced rather than asserted against the pattern:
  # `Edit` occurs inside `NotebookEdit`, so a per-tool containment check passes
  # on exactly this file.
  run gate_agrees "$(fixture_rules 'Write/NotebookEdit')" \
    "$ROOT/dnbg-workflow/hooks/check-worktree.sh" \
    "$ROOT/dnbg-workflow/hooks/hooks.json"
  [ "$status" -ne 0 ]
  [[ "$output" == *"always-on-rules.md disagree"* ]]
}

@test "a rules file naming a tool that is gated nowhere is caught" {
  # The reverse direction, which the one-directional check missed entirely: the
  # rules tell the agent Read is gated, the case and the matcher never gate it,
  # and the agent believes a protection it does not have.
  run gate_agrees "$(fixture_rules 'Edit/Write/NotebookEdit/Read')" \
    "$ROOT/dnbg-workflow/hooks/check-worktree.sh" \
    "$ROOT/dnbg-workflow/hooks/hooks.json"
  [ "$status" -ne 0 ]
  [[ "$output" == *"always-on-rules.md disagree"* ]]
}

# The "is HEAD approved?" question has exactly one correct source: an APPROVED
# review's commit oid compared to headRefOid. `dismiss_stale_reviews` is
# meaningless on a repo with `required_approving_review_count: 0`, so an answer
# read from it lets a PR merge over an unreviewed diff, and prose alone does not
# hold the line, so this pins it. The comparison itself is `scripts/pr-verdict.sh`,
# which `tests/pr-verdict.bats` covers, including that it takes the last VERDICT
# rather than the last approval.
@test "nothing reaches for branch protection to decide whether an approval counts" {
  # Any call is wrong regardless of intent: the endpoint needs
  # admin (403/404 on write-only access) and answers the wrong question. The
  # skills may still *name* the setting to explain why not to read it, so match
  # the call, not the words.
  #
  # `scripts/` is in scope alongside `skills/` because the check lives there —
  # the wrong approach is reintroducible wherever the right one is implemented,
  # and scoping this to prose would leave the actual implementation unguarded.
  if grep -rn 'branches/[^ ]*/protection' \
       "$ROOT/dnbg-workflow/skills" "$ROOT/dnbg-workflow/scripts"; then
    echo "the admin-gated protection endpoint is called — use pr-verdict.sh instead"
    false
  fi
}

# The manifest and lib.sh both state a default for each mechanical knob, and they
# are read by different audiences at different times: the manifest's is what the
# configuration dialog pre-fills, lib.sh's is what an unconfigured session
# actually uses. Two statements of one value is a drift risk taken deliberately —
# the manifest cannot supply the running default (an option nobody configured
# exports nothing to a hook), and dropping it from the manifest would leave the
# dialog offering an empty box for a knob that has a documented default. So they
# are pinned together instead.
@test "the manifest's declared defaults match the ones lib.sh falls back to" {
  local manifest="$ROOT/dnbg-workflow/.claude-plugin/plugin.json"
  # shellcheck source=../dnbg-workflow/hooks/lib.sh
  . "$ROOT/dnbg-workflow/hooks/lib.sh"

  local from_manifest
  from_manifest=$(jq -r '.userConfig.worktree_path.default' "$manifest")
  [ "$from_manifest" = "$DEFAULT_WORKTREE_PATH" ] || {
    echo "worktree_path default disagrees: manifest '$from_manifest', lib.sh '$DEFAULT_WORKTREE_PATH'"
    false
  }

  from_manifest=$(jq -r '.userConfig.claim_label.default' "$manifest")
  [ "$from_manifest" = "$DEFAULT_CLAIM_LABEL" ] || {
    echo "claim_label default disagrees: manifest '$from_manifest', lib.sh '$DEFAULT_CLAIM_LABEL'"
    false
  }

  from_manifest=$(jq -r '.userConfig.data_dir.default' "$manifest")
  [ "$from_manifest" = "$DEFAULT_DATA_DIR" ] || {
    echo "data_dir default disagrees: manifest '$from_manifest', lib.sh '$DEFAULT_DATA_DIR'"
    false
  }

  from_manifest=$(jq -r '.userConfig.main_session_handoff_size.default' "$manifest")
  [ "$from_manifest" = "$DEFAULT_MAIN_SESSION_HANDOFF_SIZE" ] || {
    echo "main_session_handoff_size default disagrees: manifest '$from_manifest', lib.sh '$DEFAULT_MAIN_SESSION_HANDOFF_SIZE'"
    false
  }

  from_manifest=$(jq -r '.userConfig.dispatched_handoff_size.default' "$manifest")
  [ "$from_manifest" = "$DEFAULT_DISPATCHED_HANDOFF_SIZE" ] || {
    echo "dispatched_handoff_size default disagrees: manifest '$from_manifest', lib.sh '$DEFAULT_DISPATCHED_HANDOFF_SIZE'"
    false
  }

  # Empty, so a field cleared in the dialog follows the data directory rather
  # than pinning the path under the default one.
  local key
  for key in retrospective_dir findings_dir; do
    from_manifest=$(jq -r ".userConfig.$key.default" "$manifest")
    [ -z "$from_manifest" ] || { echo "$key default is '$from_manifest', not empty"; false; }
  done
}

# The summary skill states the same data directory default in prose, so moving it
# is one decision across both plugins.
@test "dnbg-agent-summaries' data directory default is dnbg-workflow's" {
  local manifest="$ROOT/dnbg-agent-summaries/.claude-plugin/plugin.json"
  local skill="$ROOT/dnbg-agent-summaries/skills/summary-review/SKILL.md"
  # shellcheck source=../dnbg-workflow/hooks/lib.sh
  . "$ROOT/dnbg-workflow/hooks/lib.sh"

  [ "$(jq -r '.userConfig.data_dir.default' "$manifest")" = "$DEFAULT_DATA_DIR" ]
  [ -z "$(jq -r '.userConfig.summary_dir.default' "$manifest")" ]
  grep -qF "\`$DEFAULT_DATA_DIR\`" "$skill" || { echo "$skill does not state $DEFAULT_DATA_DIR"; false; }
}

# dnbg-comforts' hooks module resolves its own defaults, since an unset option
# reaches it as the manifest default only when the manifest declares one.
@test "dnbg-comforts' option defaults are the ones its hooks module falls back to" {
  local manifest="$ROOT/dnbg-comforts/.claude-plugin/plugin.json"
  local options="$ROOT/dnbg-comforts/hooks/options.ts"
  # shellcheck source=../dnbg-workflow/hooks/lib.sh
  . "$ROOT/dnbg-workflow/hooks/lib.sh"

  [ "$(jq -r '.userConfig.data_dir.default' "$manifest")" = "$DEFAULT_DATA_DIR" ]
  grep -qF "const DEFAULT_DATA_DIR = '$DEFAULT_DATA_DIR'" "$options" || { echo "$options does not default to $DEFAULT_DATA_DIR"; false; }
  local model
  model=$(jq -r '.userConfig.standard_model.default' "$manifest")
  grep -qF "const DEFAULT_STANDARD_MODEL = '$model'" "$options" || { echo "$options does not default to $model"; false; }
}

# `version_stamp` is pinned separately rather than as another arm above, because
# it has no lib.sh constant to compare against: it is a gate, and what an
# unconfigured session does is decided by how `version_stamp_enabled` reads an
# unset variable. A constant nothing consults would pin nothing.
#
# Its default is also the one here that is a safety property rather than a
# convenience — it puts text on PR descriptions, review bodies and issue comments
# that people who never installed this plugin will read. A dialog pre-ticked to
# on would opt every existing install in at the next update, which no amount of
# documentation undoes after the fact.
@test "the version stamp defaults to off on both sides" {
  local manifest="$ROOT/dnbg-workflow/.claude-plugin/plugin.json"
  # shellcheck source=../dnbg-workflow/hooks/lib.sh
  . "$ROOT/dnbg-workflow/hooks/lib.sh"

  [ "$(jq -r '.userConfig.version_stamp.default' "$manifest")" = "false" ] || {
    echo "the manifest offers the version stamp pre-enabled"
    false
  }
  # The resolver, not the constant: what an unconfigured session gets is decided
  # by how the resolver reads an unset variable, and a constant nothing consults
  # would pin nothing.
  ( unset CLAUDE_PLUGIN_OPTION_VERSION_STAMP; ! version_stamp_enabled ) || {
    echo "an unconfigured session stamps"
    false
  }
}

# `retrospectives` is pinned the same way and for a sibling reason: on, every
# close-out writes a file under the operator's home directory, which only whoever
# maintains these prompts reads. Pre-ticked, the next update would start leaving
# those files on every install that never asked for them.
@test "retrospectives default to off on both sides" {
  local manifest="$ROOT/dnbg-workflow/.claude-plugin/plugin.json"
  # shellcheck source=../dnbg-workflow/hooks/lib.sh
  . "$ROOT/dnbg-workflow/hooks/lib.sh"

  [ "$(jq -r '.userConfig.retrospectives.default' "$manifest")" = "false" ] || {
    echo "the manifest offers retrospectives pre-enabled"
    false
  }
  ( unset CLAUDE_PLUGIN_OPTION_RETROSPECTIVES; ! retrospectives_enabled ) || {
    echo "an unconfigured session writes retrospectives"
    false
  }
}

# Pre-ticked, the next update would start spawning reviewers that post to
# GitHub on every install that never asked for them.
@test "auto_run_spec_reviews defaults to off on both sides" {
  local manifest="$ROOT/dnbg-workflow/.claude-plugin/plugin.json"
  # shellcheck source=../dnbg-workflow/hooks/lib.sh
  . "$ROOT/dnbg-workflow/hooks/lib.sh"

  [ "$(jq -r '.userConfig.auto_run_spec_reviews.default' "$manifest")" = "false" ] || {
    echo "the manifest offers auto_run_spec_reviews pre-enabled"
    false
  }
  ( unset CLAUDE_PLUGIN_OPTION_AUTO_RUN_SPEC_REVIEWS; ! auto_run_spec_reviews_enabled ) || {
    echo "an unconfigured session runs spec reviews without asking"
    false
  }
}

@test "auto_start_pr_reviewer defaults to off on both sides" {
  local manifest="$ROOT/dnbg-workflow/.claude-plugin/plugin.json"
  # shellcheck source=../dnbg-workflow/hooks/lib.sh
  . "$ROOT/dnbg-workflow/hooks/lib.sh"

  [ "$(jq -r '.userConfig.auto_start_pr_reviewer.default' "$manifest")" = "false" ] || {
    echo "the manifest offers auto_start_pr_reviewer pre-enabled"
    false
  }
  ( unset CLAUDE_PLUGIN_OPTION_AUTO_START_PR_REVIEWER; ! auto_start_pr_reviewer_enabled ) || {
    echo "an unconfigured session starts PR reviewers without asking"
    false
  }
}

@test "the plugin exposes exactly the intended configuration keys" {
  local keys
  keys=$(jq -r '.userConfig | keys_unsorted[]' "$ROOT/dnbg-workflow/.claude-plugin/plugin.json" | sort | tr '\n' ' ')
  [ "$keys" = "auto_run_spec_reviews auto_start_pr_reviewer claim_label data_dir dispatched_handoff_size findings_dir main_session_handoff_size owners retrospective_dir retrospectives setup_notice version_stamp worktree_path " ] || {
    echo "userConfig keys are: $keys"
    echo "adding one is a deliberate decision, and it gets a row in docs/configuration.md"
    false
  }
}

# "Which PRs belong to this issue?" is asked in three places, and each answer gates
# something different: whether the reviewer wakes, whether it discovers, and whether a
# coder believes the issue is unclaimed. `closedByPullRequestsReferences` alone lists
# only PRs carrying a CLOSING KEYWORD. Since `git-workflow` has exactly one sibling
# close an issue and the rest merely mention it, a site polling only that source
# misses the shape that skill mandates: the reviewer's wait sits out its whole window
# on a real PR, and the claim check reads an in-flight multi-repo change as unclaimed.
#
# The failure is silent at every site — a wait that never fires and a claim check that
# finds nothing look exactly like a quiet issue — so prose could not hold it. This is
# the check.
#
# Two of the three sites CALL `scripts/pr-sources.sh` rather than carrying their
# own copy, so for them the question is only whether they still invoke it. The third
# is `fetch-issue-state.sh`, which asks both sources inside one batched query — it
# reads `state`, the conversation and the linked PRs together, and splitting the
# linked-PR half out to a CLI call would cost a request per tick to buy nothing.
# So it is the one site that can still narrow alone, and it is compared against the
# script rather than against prose: real code on both sides.

# Each extractor returns the API surfaces its site queries, one per line, under names
# shared across the three files so they can be compared as sets. Taking the file as an
# argument is what lets the induced-failure tests below run the real code against
# fixtures rather than only against the passing case.

# Only the lines a site actually runs — fenced-block contents for a skill, the whole
# file for a script, minus comments in both. A plain grep over the file counts a source
# NAMED in prose as a source QUERIED, and worse, counts the exemption marker's own text
# (which has to name the source it exempts) as coverage of it. Either way the check
# passes while the site stays blind, which is the single failure it exists to prevent.
pr_command_lines() {  # <file>
  case "$1" in
    # Indented fences count: a fence inside a numbered list item is still a
    # command block, and anchoring at column 0 would make every command in one
    # invisible to the checks below — a place to hide exactly what they look for.
    *.md) awk '/^[[:space:]]*```/ { inside = !inside; next } inside' "$1" ;;
    *)    cat "$1" ;;
  esac | grep -v '^[[:space:]]*#'
}

pr_sources() {  # <file>
  # `<n>` in a skill, `$PR` in the watcher, `$ISSUE` in pr-sources.sh: the same
  # endpoint spelled for three audiences, so all of them normalise to `timeline`.
  pr_command_lines "$1" \
    | grep -oE 'closedByPullRequestsReferences|issues/(<n>|\$PR|\$ISSUE)/timeline|timelineItems|gh search prs' \
    | sed 's|issues/.*/timeline|timeline|; s|timelineItems|timeline|' | sort -u
}

# A site may decline a source, but only out loud. The marker carries the reason inline,
# so the exemption is a decision on the record rather than a gap that accumulated.
pr_exemptions() {  # <file>
  # `[a-z]+( [a-z]+)*` rather than `[a-z ]+`: the latter is greedy over the space too,
  # so it captures the one before the em-dash and every exemption arrives with trailing
  # whitespace that no exact-match comparison can ever satisfy.
  grep -oE 'PR-SOURCE-EXEMPT: [a-z]+( [a-z]+)*' "$1" | sed 's/PR-SOURCE-EXEMPT: //' | sort -u
}

# Every source discovery uses must be either polled by the site or exempted by it.
# Deliberately one-directional: a site querying something discovery does not is not a
# drift this test can judge, while a site quietly seeing LESS than discovery is exactly
# the bug above.
covers_discovery() {  # <site-file> <discovery-file>
  local want have exempt missing=""
  want=$(pr_sources "$2")
  have=$(pr_sources "$1")
  exempt=$(pr_exemptions "$1")

  [ -n "$want" ] || { echo "no PR sources found in the discovery file"; return 1; }

  local s
  while IFS= read -r s; do
    [ -n "$s" ] || continue
    printf '%s\n' "$have"   | grep -qxF "$s" && continue
    printf '%s\n' "$exempt" | grep -qxF "$s" && continue
    missing="$missing $s"
  done <<EOF
$want
EOF

  [ -z "$missing" ] || {
    echo "$(basename "$1") is narrower than discovery — unhandled source(s):$missing"
    echo "  discovery: $(echo "$want" | tr '\n' ' ')"
    echo "  this site: $(echo "$have" | tr '\n' ' ')"
    echo "  exempted:  $(echo "$exempt" | tr '\n' ' ')"
    echo "poll the source, or declare 'PR-SOURCE-EXEMPT: <source> — <reason>' at the site"
    return 1
  }
}

# The canonical union, which every other site is measured against. Deliberately
# the script and not `reviewer`'s prose: a prose reference could only ever prove a
# site NAMED the same endpoints, never that it queried them the same
# way, and `covers_discovery`'s own extractor exists because a prose mention had to
# be told apart from a query.
DISCOVERY="$ROOT/dnbg-workflow/scripts/pr-sources.sh"

@test "the issue-scoped wait sees every PR source discovery does" {
  run covers_discovery "$ROOT/dnbg-workflow/scripts/fetch-issue-state.sh" "$DISCOVERY"
  echo "$output"
  [ "$status" -eq 0 ]
}

# The two prose sites cannot narrow by rewriting a query, because they have no
# query — so what is left to protect is that they still call the union rather
# than growing a private one. A site that carried its own copy would fail this by
# dropping the invocation, which is the reachable failure; one that kept
# BOTH would be caught by review, not by a grep.
@test "the prose discovery sites call the union rather than carrying a copy" {
  local f
  for f in "$ROOT/dnbg-workflow/skills/issue-workflow/references/claiming.md" \
           "$ROOT/dnbg-workflow/skills/reviewer/references/issue-mode.md"; do
    grep -q 'pr-sources\.sh' "$f" || {
      echo "$(basename "$f") no longer invokes pr-sources.sh"; false; }
    # And it must be an invocation, not a mention: the same distinction
    # `pr_command_lines` draws, applied to the call itself.
    pr_command_lines "$f" | grep -q 'pr-sources\.sh' || {
      echo "$(basename "$f") names pr-sources.sh in prose but never runs it"; false; }
  done
}

# The line itself, WINDOW=21600 included, is watch-arm.bats's to pin; this pins
# that the section runs the script for it rather than carrying a recipe.
@test "the merge stage without a re-arm line runs watch-arm.sh --merge-stage" {
  local f="$ROOT/dnbg-workflow/skills/git-workflow/references/merge-wait.md" section
  section=$(awk '/^### No re-arm line$/{inside=1; next} inside && /^##/{exit} inside' "$f")
  [ -n "$section" ] || { echo "merge-wait.md has no '### No re-arm line' section"; false; }
  printf '%s\n' "$section" > "$BATS_TEST_TMPDIR/section.md"
  # The call is a continued command, so its lines are joined before matching.
  pr_command_lines "$BATS_TEST_TMPDIR/section.md" | tr '\n' ' ' \
    | grep -q -- 'watch-arm\.sh[^#]*--role=author[^#]*--merge-stage' || {
    echo "the No re-arm line section does not run watch-arm.sh --role=author --merge-stage"; false; }
  ! pr_command_lines "$BATS_TEST_TMPDIR/section.md" | grep -q 'watch-pr\.sh' || {
    echo "the No re-arm line section builds a watch-pr.sh line by hand"; false; }
}

# Each place that tells a role to arm a watch with no printed line to run names
# the script that prints one, so none goes back to rebuilding it by hand.
@test "the sites that arm without a printed line run watch-arm.sh for their role" {
  local s="$ROOT/dnbg-workflow/skills" f
  for f in "$s/git-workflow/references/watch-results.md:--role=author" \
           "$s/reviewer/references/watch.md:--role=reviewer"; do
    pr_command_lines "${f%%:*}" | tr '\n' ' ' | grep -q -- "watch-arm\.sh[^#]*${f##*:}" || {
      echo "$(basename "${f%%:*}") does not run watch-arm.sh ${f##*:}"; false; }
  done
  grep -q 'watch-arm\.sh' "$s/reviewer/SKILL.md" || {
    echo "reviewer/SKILL.md's resume does not name watch-arm.sh"; false; }
}

# A running author watch takes the author's own push, and its printed line runs
# unchanged, so no reference may send an author to edit the head into it.
@test "no reference has the author edit a new head into a re-arm line" {
  run grep -rniE 're-arm[^.]*with the new head|change only the head|post-push rule' \
    "$ROOT/dnbg-workflow/skills" --include='*.md'
  [ -z "$output" ] || { echo "$output"; false; }
}

# The one read is given in both references and has to match what the watch
# prints, or it returns nothing.
@test "the one-read command anchors on the marker watch-pr.sh prints" {
  local s="$ROOT/dnbg-workflow/skills" f
  grep -q "printf '── report ──" "$ROOT/dnbg-workflow/scripts/watch-pr.sh" || {
    echo "watch-pr.sh no longer prints the ── report ── marker"; false; }
  for f in "$s/git-workflow/references/watch-results.md" "$s/reviewer/references/watch.md"; do
    grep -qF "sed -n '/^── report ──\$/,\$p'" "$f" || {
      echo "$(basename "$f") does not give the one-read command"; false; }
  done
}

# Claims have one implementation, so a coder's pickup and an orchestrator's read
# the same marks the same way.
@test "the claim sites call claim-issue.sh rather than carrying the gh commands" {
  local f
  for f in "$ROOT/dnbg-workflow/skills/issue-workflow/references/claiming.md" \
           "$ROOT/dnbg-workflow/skills/orchestrate/SKILL.md"; do
    grep -q 'claim-issue\.sh' "$f" || {
      echo "$(basename "$f") no longer invokes claim-issue.sh"; false; }
    ! grep -qE 'gh issue (edit .*--add-label|comment .*Claimed by)' "$f" || {
      echo "$(basename "$f") carries its own claim commands"; false; }
  done
}

# A scheduled restart hands its claims over and its successor takes them
# without asking. The handover is written in one passage and read in two, and
# all three name what claim-issue.sh prints, so a renamed flag or field there
# leaves a successor asking again, or taking a claim that was never handed over.
@test "the restart's handover and the two take-overs name what claim-issue.sh does" {
  local o="$ROOT/dnbg-workflow/skills/orchestrate" s="$ROOT/dnbg-workflow/scripts/claim-issue.sh"
  section() { awk -v h="$2" '$0 == h {inside=1; next} inside && /^## /{exit} inside' "$1"; }
  grep -q -- '--handover) HANDOVER=1' "$s" || { echo "claim-issue.sh no longer takes --handover"; false; }
  grep -q 'handed_over=\$HANDED' "$s" || { echo "claim-issue.sh no longer prints handed_over="; false; }
  tr '\n' ' ' < "$o/references/restart.md" | grep -q 'claim-issue\.sh [^`]*--handover' || {
    echo "restart.md no longer runs claim-issue.sh --handover"; false; }
  section "$o/SKILL.md" '## On start, read everything from GitHub' | grep -q 'handed_over=1' || {
    echo "SKILL.md's On start no longer names handed_over=1"; false; }
  section "$o/references/multi-issue.md" '## On start' | grep -q 'handed_over=1' || {
    echo "multi-issue.md's On start no longer names handed_over=1"; false; }
}

# A prompt as orchestrate sends it, so a test reads what an agent receives.
dispatch_prompt() { "$ROOT/dnbg-workflow/scripts/dispatch-prompt.sh" "$@" --draft-dir=/d; }

# issue-workflow's pickup skips claiming.md on the dispatch prompt's claim
# sentence, so a reworded sentence in either form silently sends every
# orchestrated author back through the full claim read.
@test "the pickup's claimed-exception names both dispatch recipes' claim sentence" {
  local a=https://github.com/o/r/issues/1 b=https://github.com/o/r/issues/2
  dispatch_prompt author --issue=$a | grep -qF 'The issue is already claimed under your session id.' || {
    echo "the author prompt no longer says the issue is already claimed under your session id"; false; }
  dispatch_prompt author --issue=$a --issue=$b | grep -qF 'The issues are already claimed under your session id.' || {
    echo "the author prompt for a set no longer says the issues are already claimed under your session id"; false; }
  tr '\n' ' ' < "$ROOT/dnbg-workflow/skills/issue-workflow/SKILL.md" | tr -s ' ' \
    | grep -qF 'the issue is, or the issues are, already claimed under your session id' || {
    echo "issue-workflow's pickup exception no longer names both claim sentences"; false; }
}

# A site file in the shape the extractor expects: commands inside a fence, everything
# else prose. Shaped as `.md` because that is the harder case — a script has no prose
# for a mention to hide in.
fixture_site() {  # <fenced-body>
  cat > "$BATS_TEST_TMPDIR/site.md" <<EOF
Prose above the block, mentioning gh search prs and closedByPullRequestsReferences
in passing — neither is a query, and neither may count as one.

\`\`\`bash
$1
\`\`\`

Prose below, same rule.
EOF
  echo "$BATS_TEST_TMPDIR/site.md"
}

@test "a site polling only the closing-keyword source is caught" {
  # Induced: a site polling only the closing-keyword source, whose miss looks
  # the same as a quiet issue.
  run covers_discovery \
    "$(fixture_site 'gh issue view <n> --json closedByPullRequestsReferences')" \
    "$DISCOVERY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"narrower than discovery"* ]]
  [[ "$output" == *"timeline"* ]]
}

@test "a source only NAMED in prose does not count as one queried" {
  # The fixture's prose names every source; the block queries two. Were mentions
  # counted, this would pass while the site never runs the third — and the same
  # accident would let the exemption marker vouch for the source it exempts.
  run covers_discovery "$(fixture_site 'gh issue view <n> --json closedByPullRequestsReferences
gh api repos/x/issues/<n>/timeline --paginate')" "$DISCOVERY"
  [ "$status" -ne 0 ]
  [[ "$output" == *"gh search prs"* ]]
}

@test "a marked exemption does count, so a fourth source is a decision not a silence" {
  run covers_discovery "$(fixture_site 'gh issue view <n> --json closedByPullRequestsReferences
gh api repos/x/issues/<n>/timeline --paginate
# PR-SOURCE-EXEMPT: gh search prs — rate-limited well below core REST.')" \
    "$DISCOVERY"
  echo "$output"
  [ "$status" -eq 0 ]
}

# What counts as a verdict is asked in two places that cannot share a query: `pr-verdict.sh`
# fetches its own payload, while `watch-pr.sh`'s level-triggered check reads the `reviews`
# already in the poll it just made — a CLI boundary there would double the request rate of
# every tick. So the SET is what has to stay pinned, and it is exactly the kind that drifts
# quietly: adding a state to one side leaves the watch waking on something the author's
# ready-to-merge check does not treat as a verdict, or missing one it does.
#
# Same extraction rule as above — run lines only, no comments. Both files have to NAME the
# excluded states to explain themselves, and a grep over whole files would read those
# explanations as agreement no matter what the queries did.
verdict_states() {  # <file>
  pr_command_lines "$1" \
    | grep -oE 'APPROVED|CHANGES_REQUESTED|DISMISSED|COMMENTED' | sort -u
}

@test "the watcher and pr-verdict.sh agree on what a verdict is" {
  local a b
  a=$(verdict_states "$ROOT/dnbg-workflow/scripts/pr-verdict.sh")
  b=$(verdict_states "$ROOT/dnbg-workflow/scripts/watch-pr.sh")
  echo "pr-verdict.sh: $(echo "$a" | tr '\n' ' ')"
  echo "watch-pr.sh:   $(echo "$b" | tr '\n' ' ')"
  [ -n "$a" ]
  [ "$a" = "$b" ]
}

# Two conventions that a suite opts into by `load`ing a file, and whose absence is
# invisible from inside the suite that forgot: a watch spawned without `trace-dir`
# files its trace in the DEVELOPER'S real directory, and one spawned without `reap`
# is stopped by nothing if an assertion fails before its kill. Both failures are
# silent and land outside the run, which is exactly the shape tests/reap.bash argues
# cannot be left to convention — "the next spawn in the suite without it inherits the
# belief and not the protection".
@test "every suite that spawns a watch loads the reaper and contains its traces" {
  local f missing=0
  # The watcher scripts and the library are the only things that start a watch, so
  # RUNNING one is what makes a suite a watch-spawning suite.
  #
  # Comment lines are excluded, and that is the selection rather than tidying. A grep
  # over whole files reads a suite that merely MENTIONS a watcher — "the gate
  # watch-pr.sh applies to .state", explaining where a rule came from — as one that
  # spawns it, and then fails it for not loading two helpers it has no use for. The
  # diagnosis is true of the text and useless about the suite, and the pressure it
  # creates is to delete the explanation. Same distinction `pr_command_lines` draws
  # above, for the same reason.
  for f in "$ROOT"/tests/*.bats; do
    grep -v '^[[:space:]]*#' "$f" \
      | grep -q 'watch-pr\.sh\|watch-issue\.sh\|lib-poll\.sh' || continue
    # Skip self. This file has to name the watcher scripts to select on them, and
    # the pattern above sits on a line the exclusion does not reach — so without this
    # coupling.bats selects itself and fails with "coupling.bats spawns a watch but
    # never loads reap": true of the text, useless as a diagnosis.
    if [ "$(basename "$f")" = "$(basename "$BATS_TEST_FILENAME")" ]; then continue; fi
    grep -q '^load reap$' "$f" || {
      echo "$(basename "$f") spawns a watch but never loads reap"; missing=1; }
    grep -q '^load trace-dir$' "$f" || {
      echo "$(basename "$f") spawns a watch but never loads trace-dir"; missing=1; }
    # `load`ing it is not the same as calling it, and only the call sets TMPDIR.
    grep -q 'contain_traces' "$f" || {
      echo "$(basename "$f") loads trace-dir but never calls contain_traces"; missing=1; }
  done
  [ "$missing" -eq 0 ]
}

# The README's skill table is a *promise per skill*, and its second and
# third columns are only true if every skill the repo ships has actually been
# classified. A skill added without a row inherits neither claim, and the table
# keeps asserting complete coverage it no longer has — the rot this pins against.
#
# The "What's in it" table is the single classification (plugin + forge);
# docs/forge-support.md points at it rather than repeating the lists, so there is
# one place to update and this check has one place to read.
readme_skill_rows() {  # <README.md> -> "<skill> <plugin> <forge>"
  # Rows of the four-column table, keyed on the leading `| \`skill\` |`. The
  # forge cell is normalised to coupled/neutral: it is prose ("GitHub only",
  # "**Any**") so that a reader gets a sentence, and matching on "any" rather
  # than the exact spelling keeps the emphasis markup free to change.
  #
  # Scoped to the table, and every cell capture excludes `|`. The second is the
  # subtle one: with a greedy `\(.*\)` for the forge cell, a row whose
  # description contained a pipe would fold the Forge cell into the description
  # and read as `coupled`. The table-diff check below compares only the skill
  # and plugin columns, so a neutral skill would be misclassified in silence —
  # the exact drift these checks exist to catch.
  #
  # `What.s` rather than the apostrophe: the heading is matched inside a
  # single-quoted awk program, where a literal `'` cannot appear.
  awk '/^## What.s in it$/{inside=1; next} inside && /^## /{exit} inside' "$1" \
    | sed -n 's/^| `\([a-z-]*\)` | `\([a-z-]*\)` | \([^|]*\) | [^|]* |$/\1 \2 \3/p' \
    | while read -r skill plugin forge; do
        case "$(printf '%s' "$forge" | tr -d '*' | tr '[:upper:]' '[:lower:]')" in
          any) printf '%s %s neutral\n' "$skill" "$plugin" ;;
          *)   printf '%s %s coupled\n' "$skill" "$plugin" ;;
        esac
      done
}

tree_skills() {  # -> "<skill> <plugin>"
  local d
  for d in "$ROOT"/dnbg-*/skills/*/; do
    [ -f "$d/SKILL.md" ] || continue
    printf '%s %s\n' "$(basename "$d")" "$(basename "$(dirname "$(dirname "$d")")")"
  done | sort
}

@test "every skill in the tree is classified in the README, under the plugin that ships it" {
  # Both directions. A missing row is the rot above; a stale row is the table
  # promising a skill that no longer exists, or naming the wrong plugin — which
  # is the specific claim `velocity-tradeoff` exists to keep honest, since its
  # value is precisely that a neutral skill sits in the coupled plugin.
  run diff <(tree_skills) <(readme_skill_rows "$ROOT/README.md" | cut -d' ' -f1,2 | sort)
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "the README classifies velocity-tradeoff as neutral inside the coupled plugin" {
  # Pinned by name rather than left to the table check above, because this exact
  # pairing is the trap: it is the only neutral skill in `dnbg-workflow`, and a
  # future edit that "tidies" the table by making the plugin's rows uniform would
  # satisfy every other check here while inverting the promise.
  run readme_skill_rows "$ROOT/README.md"
  echo "$output"
  [[ "$output" == *"velocity-tradeoff dnbg-workflow neutral"* ]]
}

# Degradation is decided per skill, and for three of the coupled skills the
# working directory is the wrong input entirely: `reviewer` judges the repo
# holding the PR it was given, and `reviewer-setup` and `work-summary` touch no
# repo at all. A cwd check in any of them refuses a flow that works — a recap of
# your GitHub week asked from a GitLab checkout. The forge-neutral pair must not
# read a remote for the same reason, one step further out.
#
# This is the shape a later consistency pass reintroduces ("all the GitHub skills
# should check the host"), so the rule is pinned rather than merely written down.
#
# Match the *call*, not the words — the same distinction the protection-endpoint
# check above draws, and for the same reason. Three of these skills name the
# command in prose precisely to say they do not run it, and a bare substring
# match reads that disclaimer as the violation it warns against. A call is the
# command at the start of a line (a fenced code block) or inside a substitution;
# an inline mention is backtick-wrapped mid-sentence. That leaves an unusual
# spelling — a call piped into on one line, say — invisible here, which is the
# accepted cost of not failing on the disclaimers.
remote_read_calls() {  # <SKILL.md>
  grep -nE '^[[:space:]]*git remote get-url|\$\([[:space:]]*git remote get-url' "$1"
}

@test "only the repo-scoped skills read the remote to decide whether to run" {
  local f skill plugin bad=0
  while read -r skill plugin; do
    case "$skill" in git-workflow|issue-workflow|issue-reviewer) continue ;; esac
    f="$ROOT/$plugin/skills/$skill/SKILL.md"
    if remote_read_calls "$f"; then
      echo "$skill is not repo-scoped but reads the origin remote — see docs/forge-support.md 'What happens on an unsupported forge'"
      bad=1
    fi
  done < <(tree_skills)
  [ "$bad" -eq 0 ]
}

@test "the two repo-scoped skills do read the remote, and say what a non-GitHub host means" {
  # The other direction: deleting the check would pass the test above trivially.
  local skill f
  for skill in git-workflow issue-workflow; do
    f="$ROOT/dnbg-workflow/skills/$skill/SKILL.md"
    # The same call-not-words matcher, so "it reads the remote" means an actual
    # runnable line and not a sentence mentioning one.
    remote_read_calls "$f" >/dev/null || {
      echo "$skill/SKILL.md never reads the origin remote, so it cannot detect the host"; false; }
    grep -qi 'github-only' "$f" || {
      echo "$skill/SKILL.md reads the host but never states the flow is GitHub-only"; false; }
    # No `origin` is explicitly not a decline. Without this the safest-looking
    # reading of "not github.com" — treat unknown as unsupported — silently
    # breaks every local-only repo, which has no forge claim either way.
    grep -q 'No `origin`\|no `origin`' "$f" || {
      echo "$skill/SKILL.md does not say what to do in a repo with no origin"; false; }
  done
}

# `issue-workflow` is repo-scoped, but the repo is the one the ISSUE lives in —
# which the working directory only reveals when the issue is named by a bare
# number. The always-on rule requires full URLs, so the URL case is the common
# path, and resolving it from cwd breaks it in both directions: a GitHub issue
# URL declines from a GitLab checkout, and a GitLab issue URL proceeds from a
# GitHub one into the `gh issue view` cascade the section exists to prevent.
#
# Structural rather than keyword-matched, because "reads the remote" is true of
# the fixed file too — the fallback is still there. What must hold is the
# precedence: the URL rule is stated BEFORE the command, so the command reads as
# the fallback rather than as the rule.
@test "issue-workflow resolves the host from the issue URL, and the remote only as a fallback" {
  local f url_rule remote_line
  f="$ROOT/dnbg-workflow/skills/issue-workflow/SKILL.md"

  url_rule=$(grep -niE 'the host is in the URL' "$f" | head -1 | cut -d: -f1)
  [ -n "$url_rule" ] || {
    echo "issue-workflow never says the host comes from the issue URL"; false; }

  remote_line=$(remote_read_calls "$f" | head -1 | cut -d: -f1)
  [ -n "$remote_line" ] || {
    echo "issue-workflow has no remote read at all, so a bare issue number cannot be resolved"; false; }

  [ "$url_rule" -lt "$remote_line" ] || {
    echo "issue-workflow reads the remote before establishing that the URL decides the host"; false; }

  # And the command is framed as the fallback, not merely placed after the rule.
  grep -qi 'fall back' "$f" || {
    echo "issue-workflow's remote read is not framed as a fallback"; false; }
}

# A decline-table cell reading `same` inherits a neighbour's rule, so when the
# skill it describes changes how it decides, the cell cannot go visibly stale: it
# still points at a neighbour whose rule is still right *for the neighbour*.
#
# This bans the inheriting placeholder, nothing more. It cannot tell whether a
# spelled-out rule is correct — checking prose against behavior would mean
# parsing one into the other, which is a worse trade than the drift it prevents.
# What it does buy is that a rule change has to touch the cell that states it.
# Keeping the artifacts honest past that
# stays a manual step, deliberately.
@test "every row of the decline table states its own rule instead of inheriting one" {
  local offenders
  # `|| true` because finding nothing is the passing case, and bats runs with
  # errexit — without it a clean table fails the assignment rather than the test.
  offenders=$(awk '/^## What happens on an unsupported forge$/{inside=1; next} inside && /^##/{exit} inside' \
      "$ROOT/docs/forge-support.md" \
    | grep -E '^\| `[a-z-]+` \|' \
    | grep -iE '\|[[:space:]]*(same|as above|ditto|likewise)[[:space:]]*\|' || true)
  if [ -n "$offenders" ]; then
    echo "$offenders"
    echo "a decline-table row inherits its rule from a neighbour — spell it out, or it cannot go visibly stale"
    false
  fi
}

# Banning an inheriting rule cannot see a row that was never added, which is how a
# coupled skill reaches the docs with no decline rule stated anywhere. The README's
# Forge column is the source: a skill it marks GitHub-only declines somewhere, and
# this is where users look for where.
@test "every forge-coupled skill has a row in the decline table" {
  local rows skill plugin forge bad=0
  rows=$(awk '/^## What happens on an unsupported forge$/{inside=1; next} inside && /^##/{exit} inside' \
      "$ROOT/docs/forge-support.md" | grep -oE '^\| `[a-z-]+`' | tr -d '|` ')
  [ -n "$rows" ] || { echo "no rows parsed out of the decline table — the extractor broke"; false; }

  while read -r skill plugin forge; do
    [ "$forge" = coupled ] || continue
    grep -qx "$skill" <<<"$rows" || {
      echo "$skill is forge-coupled in README.md but has no row in docs/forge-support.md"
      echo "  a reader hitting its decline has nowhere to look up what it checks"
      bad=1; }
  done < <(readme_skill_rows "$ROOT/README.md")
  [ "$bad" -eq 0 ]
}

# Every file under `reviewer/references/` is reachable only through the pointer
# SKILL.md carries for it — nothing else in the plugin names one, and the discovery
# check above reads issue-mode.md directly, so dropping a pointer leaves that file
# unreachable with the whole suite green. That is the silent direction, and this is
# the check for it. It matters most for the files the reviewer needs *mid-cycle*:
# an agent that never loads watch.md branches on `result=` from the names alone.
#
# Deliberately a bare filename grep: what must not vanish is the *name*, since an
# agent reading SKILL.md can only find the file by seeing it mentioned. Asserting
# the wording of the surrounding paragraph would fail on every edit that keeps the
# pointer working, which is how a check gets deleted rather than fixed.
#
# Globbed rather than enumerated so a reference file added later is covered without
# anyone remembering to come back here.
@test "SKILL.md points at every one of its reference files" {
  local ps s plugin skill f bad=0
  # Every skill whose references/ are reachable only from its own SKILL.md, as
  # <plugin>/<skill>, so a new one is covered by adding its name rather than by
  # copying the loop. issue-workflow is not here: other skills point at its
  # references directly, and `issue-workflow SKILL.md still points at each of
  # its paths` covers its own pointers.
  for ps in dnbg-workflow/reviewer dnbg-workflow/issue-reviewer \
            dnbg-workflow/git-workflow dnbg-workflow/orchestrate dnbg-workflow/setup \
            dnbg-practices/coding-practices dnbg-agent-summaries/summary-review; do
    plugin=${ps%/*}; s=${ps#*/}
    local found=0
    skill="$ROOT/$plugin/skills/$s/SKILL.md"
    # `nullglob` so an emptied references/ yields no iterations rather than one over
    # the literal pattern — without it the count below can never reach zero, and the
    # emptied case reports a missing pointer to a file named `*.md`.
    shopt -s nullglob
    for f in "$ROOT/$plugin/skills/$s/references/"*.md; do
      found=$((found + 1))
      grep -q "$(basename "$f" | sed 's/\./\\./g')" "$skill" || {
        echo "$s/SKILL.md no longer names $(basename "$f") — nothing can reach it"
        bad=1
      }
    done
    shopt -u nullglob
    # Zero files is the one way this check goes quiet: every assertion is in the loop.
    [ "$found" -gt 0 ] || { echo "$s/references/ has no .md files at all"; bad=1; }
  done
  [ "$bad" -eq 0 ]
}

# A reference is read whole, in one call, at the moment its flow needs it. This
# cap guards against that read being lost, and nothing else: token usage is not
# its concern. Measured 2026-11-01 on Claude Code 2.1.316, a dispatched subagent
# matching the main session:
# - Bash output (`cat`) is the limit that binds, and it is a size, not a token
#   count (probed with ASCII only, so bytes and characters were not told
#   apart). The harness prints no threshold: 29,618 bytes came through whole and
#   30,658 went to a saved file with only a short preview inline, so the agent
#   gets a near-empty result, not a half-read.
# - The Read tool cuts at 25,000 tokens, a cap its notice names, and returns the
#   lines before the cut. This repo's prose runs about 2.7 bytes per token,
#   roughly 66 KB.
# The cap is about two thirds of the Bash limit, leaving room for the shell's
# trailing notices and a small second file in the same call. Re-measure with
# numbered 80-byte lines ending in a sentinel line, at sizes stepping down from
# 150 KB toward 12 KB and bisecting the first gap between a cut and a whole
# read, with the Read tool and with `cat`, each from the main session and from a
# dispatched subagent, stopping each of the four once two consecutive sizes read
# whole. Globbed over every plugin so a new file is covered.
@test "no skill reference is too long to read in one call" {
  local f size bad=0 found=0
  shopt -s nullglob
  for f in "$ROOT"/*/skills/*/references/*.md; do
    found=$((found + 1))
    size=$(wc -c <"$f")
    [ "$size" -le 20000 ] || {
      echo "${f#"$ROOT"/} is $((size)) bytes — split it at a heading to 20000 or under; raise the cap only with a new measurement recorded in this test's comment"
      bad=1; }
  done
  shopt -u nullglob
  [ "$found" -gt 0 ] || { echo "no reference files found — the glob broke"; bad=1; }
  [ "$bad" -eq 0 ]
}

# A watcher's `act=` values and the tables its callers act on are one mapping,
# written twice: a token the script prints that no table defines is a hint
# nobody can follow, and a table row for a token the script never prints is a
# branch nobody takes. Checked as sets per script, over the union of its tables.
act_tokens_script() {  # <script>
  awk '/^act_for\(\)/ { on = 1 } on { print } on && /^}/ { exit }' "$1" \
    | grep -o 'echo [a-z]*' | sed 's/^echo //' | sort -u
}
act_tokens_tables() {  # <reference>...
  sed -n 's/^| `\([a-z]*\)` |.*/\1/p' "$@" | sort -u
}

@test "each watcher's act= values are the ones its callers' tables define" {
  local w="$ROOT/dnbg-workflow/scripts" s="$ROOT/dnbg-workflow/skills"
  local script tables
  script=$(act_tokens_script "$w/watch-pr.sh")
  tables=$(act_tokens_tables "$s/reviewer/references/watch.md" \
    "$s/git-workflow/references/watch-results.md")
  [ -n "$script" ] || { echo "no act= values found in watch-pr.sh"; false; }
  [ "$script" = "$tables" ] || { echo "watch-pr.sh: script [$script] tables [$tables]"; false; }
  script=$(act_tokens_script "$w/watch-issue.sh")
  tables=$(act_tokens_tables "$s/reviewer/references/issue-wait.md" \
    "$s/issue-workflow/references/spec-review-wait.md")
  [ -n "$script" ] || { echo "no act= values found in watch-issue.sh"; false; }
  [ "$script" = "$tables" ] || { echo "watch-issue.sh: script [$script] tables [$tables]"; false; }
}

# A tracking issue's parent is closed out by its orchestrator, on the closeout
# issue, so the operator has no second command to give at the end of a
# project. A site still telling them to say "close out" sends them to an entry
# no skill answers. Matched as the bare phrase, since every form of that
# instruction carries it and the noun "closeout" does not.
close_out_sites() {  # <dir> -> each line naming the command
  grep -rniE 'close out' "$1"
}

@test "nothing under orchestrate/ tells the operator to say close out" {
  run close_out_sites "$ROOT/dnbg-workflow/skills/orchestrate"
  [ "$status" -eq 1 ] || { echo "$output"; false; }
}

@test "a reference telling the operator to say close out is caught" {
  mkdir -p "$BATS_TEST_TMPDIR/orchestrate/references"
  printf 'On ACCEPTED, tell the operator: "close out <parent URL>".\n' \
    > "$BATS_TEST_TMPDIR/orchestrate/references/multi-issue.md"
  run close_out_sites "$BATS_TEST_TMPDIR/orchestrate"
  [ "$status" -eq 0 ]
}

# coding-practices' references cite rules by ID (`C10`, `E2`) and the body says
# an ID is never reused, so a renumbered or dropped rule turns every citation of
# it into a pointer at the wrong rule with nothing going red. The body's bolded
# IDs are the one definition; this holds the references to it.
practice_ids() {  # <SKILL.md> -> the IDs the body defines, one per line
  grep -oE '^- \*\*[A-Z][0-9]+\b' "$1" | sed 's/^- \*\*//'
}

@test "every rule ID a coding-practices reference cites is defined once in its SKILL.md" {
  local dir="$ROOT/dnbg-practices/skills/coding-practices"
  local defined dupes cited bad=0
  defined=$(practice_ids "$dir/SKILL.md")
  [ -n "$defined" ] || { echo "no rule IDs found in SKILL.md — the extractor broke"; false; }
  dupes=$(printf '%s\n' "$defined" | sort | uniq -d)
  [ -z "$dupes" ] || { echo "IDs defined more than once: $dupes"; bad=1; }
  # A citation is a bare ID token; the letters are the groups the body defines.
  cited=$(grep -ohE "\b[$(printf '%s\n' "$defined" | cut -c1 | sort -u | tr -d '\n')][0-9]+\b" "$dir/references/"*.md | sort -u)
  local id
  for id in $cited; do
    printf '%s\n' "$defined" | grep -qx "$id" || { echo "references cite $id, which SKILL.md does not define"; bad=1; }
  done
  [ "$bad" -eq 0 ]
}

# `process-review` groups by the retrospective's headings, so a heading the
# writer spells one way and the reader another is a whole section that never
# joins a pattern. "The prompt" in retrospective.md is the one spelling, which
# write-retrospective.sh prints and enforces; the fixture batch process-review
# is exercised on has to match it too.
retrospective_headings() {  # <file> -> the `## ` headings, in order
  grep '^## ' "$1"
}

prompt_headings() {  # -> "The prompt"'s questions, as `## ` headings
  awk '/^## The prompt$/ { on = 1; next } on && (/^## / || /^Under them:/) { exit } on && /^- \*\*/' \
    "$ROOT/dnbg-workflow/skills/process-review/references/retrospective.md" |
    sed -n 's/^- \*\*\([^*]*\)\*\*:.*/## \1/p'
}

# A retrospective the script writes, from the session-usage fixture, so it
# carries both `usage` and `children`.
scripted_retrospective() {  # -> its path
  local home="$BATS_TEST_TMPDIR/home" id=0b6c1e1a-1111-4222-8333-444455556666
  local project="$BATS_TEST_TMPDIR/config/projects/-x"
  mkdir -p "$home" "$project/$id"
  cp "$ROOT/tests/fixtures/session-usage/main.jsonl" "$project/$id.jsonl"
  cp -R "$ROOT/tests/fixtures/session-usage/subagents" "$project/$id/subagents"
  prompt_headings | awk '{ print; print ""; print "Nothing."; print "" }' > "$BATS_TEST_TMPDIR/body.md"
  # The main transcript's nonce, for `children`. That is a session's usage,
  # which the script posts: a `gh` that fails keeps the post off the network,
  # and the file is written either way.
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/bin/sh\nexit 1\n' > "$BATS_TEST_TMPDIR/bin/gh"; chmod +x "$BATS_TEST_TMPDIR/bin/gh"
  local out v
  for v in $(compgen -v DNBG_); do unset "$v"; done
  out=$(PATH="$BATS_TEST_TMPDIR/bin:$PATH" HOME="$home" XDG_CONFIG_HOME="$home/xdg" \
    CLAUDE_CONFIG_DIR="$BATS_TEST_TMPDIR/config" CLAUDE_CODE_SESSION_ID=$id \
    "$ROOT/dnbg-workflow/scripts/write-retrospective.sh" usage-0000000000000000 --role=orchestrator \
    --issue=https://github.com/acme/widgets/issues/52 --body="$BATS_TEST_TMPDIR/body.md" --root="$BATS_TEST_TMPDIR/retro" \
    2>/dev/null | sed -n 's/^result=OK path=\([^ ]*\) .*/\1/p') || true
  printf '%s' "$out"
}

frontmatter_keys() {  # <file> -> its frontmatter's keys, indentation kept, values dropped
  awk 'NR == 1 { next } /^---$/ { exit } { print }' "$1" | sed -E 's/^( *(- )?[a-z_]+):.*/\1/' | uniq
}

@test "every retrospective fixture carries the prompt's headings and frontmatter" {
  local want f n=0 bad=0
  want=$(prompt_headings)
  [ "$(printf '%s\n' "$want" | wc -l)" -eq 5 ] || {
    echo "retrospective.md's prompt does not carry five headings:"; echo "$want"; false; }
  for f in "$ROOT"/tests/fixtures/retrospectives/*/*/*.md; do
    n=$((n + 1))
    [ "$(retrospective_headings "$f")" = "$want" ] || {
      echo "$(basename "$f") headings differ from the prompt"; bad=1; }
    local field
    for field in tags role issue plugin_version date; do
      sed -n '2,/^---$/p' "$f" | grep -q "^$field:" || {
        echo "$(basename "$f") has no $field in its frontmatter"; bad=1; }
    done
  done
  [ "$n" -ge 3 ] || { echo "fewer than three retrospective fixtures"; bad=1; }
  [ "$bad" -eq 0 ]
}

# process-review is exercised on the fixture batch, so a file the script writes
# has to be shaped as a fixture is: the same keys, nested the same way, and the
# same headings. The orchestrator fixture is the one with `children`.
@test "a retrospective write-retrospective.sh writes is shaped as the fixtures are" {
  local f fixture="$ROOT/tests/fixtures/retrospectives/acme/widgets/2026-10-15T090200Z-52-orchestrator.md"
  f=$(scripted_retrospective)
  [ -s "$f" ] || { echo "the script wrote no file"; false; }
  [ "$(frontmatter_keys "$f")" = "$(frontmatter_keys "$fixture")" ] || {
    diff <(frontmatter_keys "$fixture") <(frontmatter_keys "$f"); false; }
  [ "$(retrospective_headings "$f")" = "$(retrospective_headings "$fixture")" ]
  [ "$(sed -n 's/^plugin_version: //p' "$f")" = "$(jq -r .version "$ROOT/dnbg-workflow/.claude-plugin/plugin.json")" ]
}

# Without the session-start note, process-review's own report takes its version
# from the manifest path its SKILL.md gives relative to the skill's base
# directory. A path that no longer resolves leaves every default install
# writing `none`.
@test "the manifest path process-review reads plugin_version from resolves" {
  local skill="$ROOT/dnbg-workflow/skills/process-review/SKILL.md"
  local rel
  rel=$(grep -oE '"<skill-dir>/[^"]*plugin\.json"' "$skill" | tr -d '"' | sed 's|^<skill-dir>/||')
  [ -n "$rel" ] || { echo "process-review/SKILL.md names no manifest path"; false; }
  jq -e '.version | length > 0' "$ROOT/dnbg-workflow/skills/process-review/$rel" >/dev/null || {
    echo "<skill-dir>/$rel does not resolve to a manifest with a version"; false; }
}

# The same path, from the findings entry format. Its writers come from three
# skills, and `<skill-dir>/../../` reaches the manifest from any of them.
@test "the manifest path entry.md reads plugin_version from resolves" {
  local tmpl="$ROOT/dnbg-workflow/skills/findings-review/references/entry.md"
  local rel
  rel=$(grep -oE '"<skill-dir>/[^"]*plugin\.json"' "$tmpl" | tr -d '"' | sed 's|^<skill-dir>/||')
  [ -n "$rel" ] || { echo "entry.md names no manifest path"; false; }
  jq -e '.version | length > 0' "$ROOT/dnbg-workflow/skills/git-workflow/$rel" >/dev/null || {
    echo "<skill-dir>/$rel does not resolve to a manifest with a version"; false; }
}

# The three-heading report is defined once, and every site that produces it
# cites that definition, which in turn cites the findings entry format. A site
# that stops citing it grows its own copy, and the copies drift.
@test "every report site cites the shared report, and it the findings entry format" {
  local report="findings-review/references/report.md" f
  grep -q '<skill-dir>/\.\./findings-review/references/entry\.md' \
    "$ROOT/dnbg-workflow/skills/$report" || { echo "$report no longer cites entry.md"; false; }
  for f in git-workflow/references/merge.md git-workflow/references/post-merge.md \
           reviewer/references/watch.md orchestrate/SKILL.md \
           issue-reviewer/references/rounds.md issue-workflow/references/spec-review-rounds.md; do
    grep -q "<skill-dir>/\.\./$report" "$ROOT/dnbg-workflow/skills/$f" || {
      echo "$f no longer cites <skill-dir>/../$report"; false; }
  done
}

# Prose here is hard-wrapped, so a phrase can straddle a line break; matching
# over the file joined onto one line finds it wherever the wrap falls.
joined() {  # <file> -> the file on one line, runs of spaces squeezed
  tr '\n' ' ' < "$1" | tr -s ' '
}

# Wording that only retrospectives' on state produces. Retrospectives are off by
# default, so a site that names one of these unconditionally has an agent write a
# file, or ask for a path, that the default forbids.
ON_STATE_WORDING='retrospective section|retrospective path|write the retrospective'
on_state_wording() {  # <file> -> each on-state phrase it carries
  joined "$1" | grep -oiE "$ON_STATE_WORDING"
}

# A retrospective is written at the end of a role's work, by the role's own
# skill, so a standalone session writes one as a dispatched agent does. An
# agent definition that asks for one makes it depend on the dispatch again.
#
# Whether that close-out writes a file is decided by the gate, "When a
# retrospective is written", so each site cites the gate by name rather than
# describing one state's result.
@test "each role's close-out cites the retrospective gate, and no agent definition asks for one" {
  local retro="process-review/references/retrospective.md" f text
  for f in git-workflow/references/post-merge.md reviewer/references/watch.md \
           reviewer/references/issue-mode-wait.md orchestrate/SKILL.md \
           orchestrate/references/findings-fold.md \
           issue-reviewer/references/rounds.md issue-workflow/references/spec-review-rounds.md; do
    text=$(joined "$ROOT/dnbg-workflow/skills/$f")
    [[ $text == *"<skill-dir>/../$retro"* ]] || {
      echo "$f no longer cites <skill-dir>/../$retro"; false; }
    [[ $text == *'"When a retrospective is written"'* ]] || {
      echo "$f no longer cites \"When a retrospective is written\""; false; }
  done
  if grep -n retrospective "$ROOT"/dnbg-workflow/agents/*.md; then
    echo "an agent definition asks for a retrospective"; false
  fi
}

# With retrospectives on, a role's own close-out is the script, and the
# reference is named only for when they are off, so no role reads it on the way
# to the prompt. orchestrate's SKILL.md routes its own close-out through
# findings-fold.md.
@test "each role's own close-out names write-retrospective.sh --begin, and the gate only when off" {
  local f text
  for f in git-workflow/SKILL.md git-workflow/references/post-merge.md reviewer/references/watch.md \
           reviewer/references/issue-mode-wait.md orchestrate/references/findings-fold.md \
           orchestrate/references/restart.md \
           issue-reviewer/references/rounds.md issue-workflow/references/spec-review-rounds.md; do
    text=$(joined "$ROOT/dnbg-workflow/skills/$f")
    [[ $text =~ [Ww]ith\ retrospectives\ on,\ [^.]*'`"<skill-dir>/../../scripts/write-retrospective.sh" --begin`' ]] ||
      [[ $text =~ [Ww]ith\ retrospectives\ on,\ follow\ what\ \`(mark-ready|post-merge)\.sh\`\ printed\ under\ '`── retrospective ──`, or, when that is missing or lost to compaction, what `"<skill-dir>/../../scripts/write-retrospective.sh" --begin`' ]] || {
      echo "$f does not go from retrospectives on to write-retrospective.sh --begin"; false; }
    [[ $text == *'With them off, follow '*'"When a retrospective is written"'* ]] || {
      echo "$f does not keep the gate for retrospectives off"; false; }
  done
}

# The author's scripts print the prompt only when told to, so the calls say so.
@test "the author's close-out scripts are called with --retrospective" {
  local g="$ROOT/dnbg-workflow/skills/git-workflow" f
  for f in SKILL.md references/review-rounds.md references/post-merge.md; do
    [[ $(joined "$g/$f") =~ (mark-ready|post-merge)\.sh\"[^\"]*--retrospective ]] || {
      echo "git-workflow/$f calls its script without --retrospective"; false; }
  done
}

# The steps, layout, naming and comment recipe the scripts own are stated in
# them alone, so the prose cannot drift from what runs.
@test "post-merge.md and retrospective.md leave to the scripts what the scripts do" {
  local pm="$ROOT/dnbg-workflow/skills/git-workflow/references/post-merge.md"
  local retro="$ROOT/dnbg-workflow/skills/process-review/references/retrospective.md"
  grep -q '"<skill-dir>/../../scripts/post-merge.sh" <owner>/<repo> <num>' "$pm"
  ! grep -nE 'git worktree remove|git branch -[dD]|pull --ff-only|git/refs/heads' "$pm" || false
  ! grep -nE 'session-usage\.sh|as-role\.sh|gh issue comment|^```markdown|<YYYY-MM-DD>T' "$retro" || false
}

# retrospective.md is the gate and states both states; report.md is the shared
# report definition and names both too.
@test "no skill names a retrospective's path, section or writing outside the gate" {
  local f rel bad=0 n=0
  while IFS= read -r f; do
    rel=${f#"$ROOT"/dnbg-workflow/skills/}
    case "$rel" in
      process-review/*|findings-review/references/report.md) continue ;;
    esac
    n=$((n + 1))
    if on_state_wording "$f"; then
      echo "  ^ in $rel: route it through retrospective.md's \"When a retrospective is written\""
      bad=1
    fi
  done < <(find "$ROOT/dnbg-workflow/skills" -name '*.md')
  [ "$n" -gt 0 ] || { echo "found no skill files to scan"; false; }
  [ "$bad" -eq 0 ]
}

# Two of the fixture's three phrases straddle a line break, so a line-by-line
# match finds one and fails this.
@test "the on-state wording check finds a phrase wrapped across lines" {
  printf '%s\n' "Name each agent's retrospective path; yours goes in the report's Retrospective" \
    "  section, and write the" "  retrospective per the file." > "$BATS_TEST_TMPDIR/wrapped.md"
  run on_state_wording "$BATS_TEST_TMPDIR/wrapped.md"
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 3 ] || { echo "found: $output"; false; }
}

tree_agents() {  # -> each agent definition's path
  local f
  for f in "$ROOT"/dnbg-*/agents/*.md; do
    [ -f "$f" ] && printf '%s\n' "$f"
  done
}

# A plain (unquoted) `description:` scalar is not valid YAML, or is not the
# string it looks like, on any of these:
#
# - `#` at the start or after whitespace starts a comment, so the description
#   ends there and every trigger after it is never seen. The frontmatter still
#   parses.
# - `:` before a space or at the end, or a leading YAML indicator such as a
#   backtick, is a YAML syntax error.
#
# `claude plugin validate --strict` passed ` #`, `a: b` and a leading backtick
# when checked, so this check holds plain scalars to the spec rather than to the
# validator's leniency. The validator does reject a quoted value that fails to
# parse, such as an invalid `\` escape, so quoted values are left to it.
#
# A block scalar (`|` or `>`) is valid YAML, but this check reads one line, so a
# description stays on that line.
@test "every skill and agent description survives YAML plain-scalar parsing" {
  local f rel v skill plugin bad=0 skills=0 agents=0
  local tab=$'\t'
  while read -r f; do
    rel=${f#"$ROOT"/}
    # Read the frontmatter alone: a body that shows example frontmatter is not
    # this file's own.
    v=$(sed -n '2,/^---$/{s/^description: //p;}' "$f")
    sed -n '2,/^---$/p' "$f" | grep -q '^name:' || { echo "$rel has no name: in its frontmatter"; bad=1; }
    [ -n "$v" ] || { echo "$rel has no description:"; bad=1; continue; }
    case "$v" in
      \"*|\'*) ;;
      \|*|\>*)
        echo "$rel: description is a block scalar — keep it on the description: line"
        echo "  quote the value if it needs YAML-special characters"
        bad=1 ;;
      \#*)
        echo "$rel: description starts with '#' — YAML reads it as a comment and the description is empty"
        echo "  quote the value"
        bad=1 ;;
      [\`@\*\&\!\[\{%]*|"- "*|"? "*)
        echo "$rel: description starts with a YAML indicator — the whole frontmatter is dropped"
        echo "  quote the value"
        bad=1 ;;
      *": "*|*":$tab"*|*:)
        echo "$rel: description contains an unquoted ':' before a space or at the end — YAML will drop the whole frontmatter"
        echo "  use an em dash, or quote the value"
        bad=1 ;;
      *" #"*|*"$tab#"*)
        echo "$rel: description contains an unquoted '#' after whitespace — YAML truncates it there"
        echo "  quote the value"
        bad=1 ;;
    esac
  done < <(
    while read -r skill plugin; do printf '%s\n' "$ROOT/$plugin/skills/$skill/SKILL.md"; done < <(tree_skills)
    tree_agents
  )
  skills=$(tree_skills | wc -l); agents=$(tree_agents | wc -l)
  [ "$skills" -gt 0 ] || { echo "found no SKILL.md files — tree_skills broke"; false; }
  [ "$agents" -gt 0 ] || { echo "found no agent files — tree_agents broke"; false; }
  [ "$bad" -eq 0 ]
}

# An ERROR reason the prose does not name falls into a catch-all, and all three
# consumers say that must not happen — a watch that could not see gets reported as
# a quiet issue. The set lives in four places, so it is pinned to the one that
# emits it. Only this direction is checked: a reason the script gained and the
# prose lacks. The reverse needs an extractor over prose, which would be fragile
# in exactly the way this test is not.
@test "every watch-issue ERROR reason is documented wherever the watch is dispatched" {
  local src="$ROOT/dnbg-workflow/scripts/fetch-issue-state.sh"
  local reasons r f bad=0
  reasons=$(grep -oE '\bfail [a-z-]+' "$src" | sed 's/^fail //' | sort -u)
  [ -n "$reasons" ] || { echo "no fail reasons found in $(basename "$src") — the extractor broke"; false; }

  for f in "$ROOT/dnbg-workflow/skills/reviewer/references/issue-wait.md" \
           "$ROOT/dnbg-workflow/skills/issue-reviewer/references/rounds.md" \
           "$ROOT/dnbg-workflow/skills/issue-workflow/references/spec-review-wait.md"; do
    for r in $reasons; do
      # Hyphen-aware boundary: without it `issue-query` matches inside
      # `issue-query-shape` and an undocumented reason reads as covered.
      grep -qE "(^|[^a-z-])${r}([^a-z-]|\$)" "$f" || {
        echo "${f#"$ROOT"/} does not name ERROR reason '$r' — it would fall to the catch-all"
        bad=1; }
    done
  done

  # The script's own header is a fifth copy, and the one a reader builds a
  # dispatch table from.
  for r in $reasons; do
    sed -n '1,40p' "$src" | grep -q "$r" || {
      echo "$(basename "$src") emits '$r' but its header does not declare it"
      bad=1; }
  done
  [ "$bad" -eq 0 ]
}

@test "every fetch-issue-set ERROR reason is named where the set is snapshotted" {
  local src="$ROOT/dnbg-workflow/scripts/fetch-issue-set.sh"
  local skill="$ROOT/dnbg-workflow/skills/issue-reviewer/SKILL.md"
  local reasons r bad=0
  reasons=$(grep -oE '\bfail [a-z-]+' "$src" | sed 's/^fail //' | sort -u)
  [ -n "$reasons" ] || { echo "no fail reasons found in $(basename "$src") — the extractor broke"; false; }
  # The prose that dispatches on the result: after the call's closing fence, up to
  # the next fence. A reason named in another section of SKILL.md does not count.
  local para
  para=$(awk '/fetch-issue-set\.sh" <owner>/ { call = 1; next }
              call && /^```/ { if (inside) exit; inside = 1; next }
              inside' "$skill")
  [ -n "$para" ] || { echo "SKILL.md no longer calls fetch-issue-set.sh — the extractor broke"; false; }
  for r in $reasons; do
    # Hyphen-aware boundary, so `issue-query` is not satisfied by `issue-query-shape`.
    grep -qE "(^|[^a-z-])${r}([^a-z-]|\$)" <<<"$para" || {
      echo "issue-reviewer/SKILL.md's fetch-issue-set paragraph does not name ERROR reason '$r'"; bad=1; }
    sed -n '/^# Prints/,/^set -euo/p' "$src" | grep -qE "(^|[^a-z-])${r}([^a-z-]|\$)" || {
      echo "$(basename "$src") emits '$r' but its header does not declare it"; bad=1; }
  done
  [ "$bad" -eq 0 ]
}

# Both pickup entry points, resolving an issue and orchestrating one, ask the same
# question of an issue in a project. One reference carries it, so each site must
# send the reader there, and before its claim: asked after the claim, the question
# would leave a child claimed by a session the operator then routes elsewhere.
@test "both pickup entry points send the reader to the one project check, before claiming" {
  local ref="$ROOT/dnbg-workflow/skills/issue-workflow/references/project-pickup.md"
  local f at claim bad=0
  for f in "$ROOT/dnbg-workflow/skills/issue-workflow/references/claiming.md" \
           "$ROOT/dnbg-workflow/skills/orchestrate/SKILL.md"; do
    at=$(grep -n 'references/project-pickup\.md' "$f" | head -1 | cut -d: -f1)
    claim=$(grep -nE -- '--claim`|\*\*2\. Claim it\.\*\*' "$f" | head -1 | cut -d: -f1)
    [ -n "$at" ] || { echo "$(basename "$f") no longer names references/project-pickup.md"; bad=1; continue; }
    [ -n "$claim" ] || { echo "$(basename "$f") has no claim step — the extractor broke"; bad=1; continue; }
    [ "$at" -lt "$claim" ] || {
      echo "$(basename "$f") sends the reader to the project check after its claim"; bad=1; }
  done
  grep -q 'scripts/issue-project\.sh' "$ref" || {
    echo "project-pickup.md no longer calls issue-project.sh"; bad=1; }
  local o
  for o in 'Orchestrate it (Recommended)' 'Decompose it now (Recommended)' 'Stop' \
           'Orchestrate the project (Recommended)' 'Address this issue on its own'; do
    grep -qF "**\"$o\"**" "$ref" || { echo "project-pickup.md lost the picker option '$o'"; bad=1; }
  done
  [ "$(grep -cF '**"Stop"**' "$ref")" -ge 2 ] || {
    echo "project-pickup.md lost one of its two Stop options"; bad=1; }
  local rounds="$ROOT/dnbg-workflow/skills/issue-workflow/references/spec-review-rounds.md"
  for o in 'Accept (Recommended)' 'Not yet'; do
    grep -qF "**\"$o\"**" "$rounds" || { echo "spec-review-rounds.md lost the acceptance option '$o'"; bad=1; }
  done
  [ "$bad" -eq 0 ]
}

# Each place that sends an issue body to spec review hands it over through one
# section, which offers to spawn the reviewer and otherwise tells the operator
# this session answers the rounds and arms the first watch. A site that names
# the reviewer prompt on its own leaves the operator not knowing who answers,
# and nobody watching for round 1.
@test "every spec-review handoff goes through the one handoff section" {
  local refs="$ROOT/dnbg-workflow/skills/issue-workflow/references"
  local section='Handing the issue to its reviewer' o f bad=0
  grep -qF "## $section" "$refs/spec-review-rounds.md" || {
    echo "spec-review-rounds.md lost the '$section' section"; bad=1; }
  for o in 'Spawn the reviewer (Recommended)' 'You start the reviewer'; do
    grep -qF "**\"$o\"**" "$refs/spec-review-rounds.md" || {
      echo "spec-review-rounds.md lost the handoff option '$o'"; bad=1; }
  done
  for f in creating decomposing project-pickup; do
    grep -qF "\"$section\"" "$refs/$f.md" || {
      echo "$f.md no longer hands over through '$section'"; bad=1; }
  done
  [ "$bad" -eq 0 ]
}

# A plain issue filed on its own, and each batch filed by findings-review,
# process-review or a closeout, is offered its spec review with one question whose first option
# enters the spawn branch by its heading, skipping the "Who runs the spec
# review?" picker.
@test "filing offers the spec review and enters the spawn branch by heading" {
  local refs="$ROOT/dnbg-workflow/skills/issue-workflow/references" o bad=0
  grep -qF '### Spawn the reviewer' "$refs/spec-review-rounds.md" || {
    echo "spec-review-rounds.md lost the 'Spawn the reviewer' heading"; bad=1; }
  sed -n '/^## Offer the spec review$/,/^### /p' "$refs/filing.md" | tr '\n' ' ' | tr -s ' ' \
    | grep -qF '"Spawn the reviewer"' || {
    echo "filing.md's per-issue offer no longer enters the spawn branch by its heading"; bad=1; }
  for o in 'Spec-review it now (Recommended)' 'Not now'; do
    grep -qF "**\"$o\"**" "$refs/filing.md" || {
      echo "filing.md lost the offer option '$o'"; bad=1; }
  done
  [ "$bad" -eq 0 ]
}

# How a spawned reviewer is dispatched and its questions, failures and close-out
# handled is written once, and the PR flow and the spec review both cite it.
@test "the PR flow, the shepherd and the spec review handle a spawned reviewer through one reference" {
  local s="$ROOT/dnbg-workflow/skills" f
  for f in git-workflow/references/review-rounds.md shepherd/SKILL.md \
           issue-workflow/references/spec-review-rounds.md; do
    grep -qF 'references/spawned-reviewer.md' "$s/$f" || { echo "$f no longer cites spawned-reviewer.md"; false; }
  done
  # The closing-line variants are reviewer-start.sh's.
  ! grep -qF 'if no reviewer is already on this PR' "$s/git-workflow/references/review-rounds.md"
}

# The batch offer is written once, in filing.md, and each flow that files a
# batch cites it rather than carrying its own copy, which drifts.
@test "every batch-filing flow offers the spec review through filing.md's batch form" {
  local section='Offer the spec review for a batch' f filing bad=0
  filing="$ROOT/dnbg-workflow/skills/issue-workflow/references/filing.md"
  grep -qF "### $section" "$filing" || {
    echo "filing.md lost the '$section' heading"; bad=1; }
  sed -n "/^### $section\$/,/^## /p" "$filing" | tr '\n' ' ' | tr -s ' ' \
    | grep -qF '"Spawn the reviewer"' || {
    echo "filing.md's '$section' no longer enters the spawn branch by its heading"; bad=1; }
  for f in findings-review/SKILL.md process-review/SKILL.md orchestrate/references/closeout.md; do
    joined "$ROOT/dnbg-workflow/skills/$f" | grep -qF "\"$section\"" || {
      echo "$f no longer cites '$section'"; bad=1; }
  done
  [ "$bad" -eq 0 ]
}

# A dispatched agent cannot offer the spec review of an issue it files, so it
# reports a fixed line that orchestrate matches to make the offer itself. A
# rewording on one side alone leaves the filing unreviewed with nothing failing.
@test "the line a dispatched filer reports is the line orchestrate acts on" {
  local filing="$ROOT/dnbg-workflow/skills/issue-workflow/references/filing.md"
  local orch="$ROOT/dnbg-workflow/skills/orchestrate/SKILL.md" given matched
  filed_lines() {  # stdin -> each distinct backticked `Filed, …` line it names
    tr '\n' ' ' | tr -s ' ' | grep -oE '`Filed, [^`]*`' | sort -u
  }
  given=$(filed_lines < "$filing")
  matched=$(sed -n '/^## Wait on subagent reports$/,/^## /p' "$orch" | filed_lines)
  [ -n "$given" ] || { echo "filing.md names no 'Filed, …' report line — the extractor broke"; false; }
  [ "$(wc -l <<<"$given")" -eq 1 ] || { echo "filing.md names more than one report line:"; echo "$given"; false; }
  [ "$given" = "$matched" ] || {
    echo "filing.md gives $given but orchestrate's 'Wait on subagent reports' matches '${matched:-nothing}'"; false; }
}

@test "every issue-project ERROR reason is named where the lookup is read" {
  local src="$ROOT/dnbg-workflow/scripts/issue-project.sh"
  local ref="$ROOT/dnbg-workflow/skills/issue-workflow/references/project-pickup.md"
  local reasons r bad=0
  reasons=$(grep -oE '\bfail [a-z-]+' "$src" | sed 's/^fail //' | sort -u)
  [ -n "$reasons" ] || { echo "no fail reasons found in $(basename "$src") — the extractor broke"; false; }
  for r in $reasons; do
    grep -qE "(^|[^a-z-])${r}([^a-z-]|\$)" "$ref" || {
      echo "project-pickup.md does not name issue-project ERROR reason '$r'"; bad=1; }
    sed -n '/^# Exactly one/,/^set -euo/p' "$src" | grep -qE "(^|[^a-z-])${r}([^a-z-]|\$)" || {
      echo "$(basename "$src") emits '$r' but its header does not declare it"; bad=1; }
  done
  [ "$bad" -eq 0 ]
}

@test "every ready-set ERROR reason is named where the loop reads the set" {
  local src="$ROOT/dnbg-workflow/scripts/ready-set.sh"
  local doc="$ROOT/dnbg-workflow/skills/orchestrate/references/multi-issue.md"
  local reasons r bad=0
  reasons=$(grep -oE '\bfail [a-z-]+' "$src" | sed 's/^fail //' | sort -u)
  [ -n "$reasons" ] || { echo "no fail reasons found in $(basename "$src") — the extractor broke"; false; }
  # From the call's fence to the end of that list item: the prose that dispatches
  # on the result.
  local para
  para=$(awk '/ready-set\.sh" <owner>/ { call = 1; next }
              call && /^ *```/ { inside = 1; next }
              inside && /^[0-9]+\. / { exit }
              inside' "$doc")
  [ -n "$para" ] || { echo "multi-issue.md no longer calls ready-set.sh — the extractor broke"; false; }
  for r in $reasons; do
    grep -qE "(^|[^a-z-])${r}([^a-z-]|\$)" <<<"$para" || {
      echo "multi-issue.md's ready-set paragraph does not name ERROR reason '$r'"; bad=1; }
    sed -n '/^# Prints/,/^set -euo/p' "$src" | grep -qE "(^|[^a-z-])${r}([^a-z-]|\$)" || {
      echo "$(basename "$src") emits '$r' but its header does not declare it"; bad=1; }
  done
  [ "$bad" -eq 0 ]
}

# post-merge.sh passes these reasons on to the agent, and the header is the only
# place that says what each means.
@test "issue-blocking.sh's header declares every ERROR reason it emits" {
  local src="$ROOT/dnbg-workflow/scripts/issue-blocking.sh" reasons r bad=0
  reasons=$(grep -oE '\bfail [a-z-]+' "$src" | sed 's/^fail //' | sort -u)
  [ -n "$reasons" ] || { echo "no fail reasons found — the extractor broke"; false; }
  for r in $reasons; do
    sed -n '/^# Prints/,/^set -euo/p' "$src" | grep -qE "(^|[^a-z-])${r}([^a-z-]|\$)" || {
      echo "issue-blocking.sh emits '$r' but its header does not declare it"; bad=1; }
  done
  [ "$bad" -eq 0 ]
}

# The ready set holds a child until its latest spec or set review verdict reads
# READY, and finds that verdict by the first line `issue-reviewer` posts. A
# reworded heading would hold every child of a reviewed project forever, with
# `no-ready-verdict` as the only sign. So each form the reviewer is told to write
# is fed through the script as the verdict on a child, which must come out ready.
documented_verdict_lines() {  # -> one first line per documented form, filled in
  cat "$ROOT/dnbg-workflow/skills/issue-reviewer/SKILL.md" \
      "$ROOT/dnbg-workflow/skills/issue-reviewer/references/design-review.md" \
    | tr '\n' ' ' \
    | grep -oE '`[^`]*(Spec|Set) review[^`]*, round *<n>: *(<verdict>|READY)[^`]*`' \
    | tr -d '`' | sed -E 's/ +/ /g; s/<n>/1/; s/<verdict>/READY/'
  # Set review is named by word only, as a substitution into the spec form.
  grep -q '`Set review` in a set' "$ROOT/dnbg-workflow/skills/issue-reviewer/SKILL.md" \
    && echo '**Set review, round 1: READY**'
}

@test "every verdict line issue-reviewer documents is one the ready set reads" {
  local stub="$BATS_TEST_TMPDIR/bin" lines line n=0
  mkdir -p "$stub"
  printf '#!/usr/bin/env bash\ncat "$ANSWER"\n' > "$stub/gh"; chmod +x "$stub/gh"
  lines=$(documented_verdict_lines)
  [ "$(grep -c . <<<"$lines")" -ge 3 ] || { echo "found only: $lines — the extractor broke"; false; }
  while IFS= read -r line; do
    n=$((n + 1))
    jq -cn --arg v "$line" '
      def c: {nodes: [{author: {login: "bot[bot]"}, body: $v}]};
      {data: {repository: {issue: {url: "u/1", number: 1, oldest: c, newest: (c + {totalCount: 1}),
        subIssues: {totalCount: 1, nodes: [{url: "u/2", number: 2, title: "t", state: "OPEN",
          assignees: {totalCount: 0, nodes: []}, labels: {totalCount: 0, nodes: []},
          blockedBy: {totalCount: 0, nodes: []}, comments: c}]}}}}}' > "$BATS_TEST_TMPDIR/a.json"
    run env PATH="$stub:$PATH" ANSWER="$BATS_TEST_TMPDIR/a.json" \
      "$ROOT/dnbg-workflow/scripts/ready-set.sh" o/r 1 --slug=bot
    if [[ "$(tail -1 <<<"$output")" != *" ready=1 "* ]] \
       || [ "$(head -1 <<<"$output" | jq .parent.spec_review)" != true ]; then
      echo "documented verdict line not read: $line"; echo "$output"; return 1
    fi
  done < <(printf '%s\n' "$lines")
  [ "$n" -ge 3 ]
}

@test "the two issue reviews each name the other" {
  local spec="$ROOT/dnbg-workflow/skills/issue-reviewer/SKILL.md"
  local pr="$ROOT/dnbg-workflow/skills/reviewer/SKILL.md"

  grep -q 'issue-mode\.md' "$spec" || {
    echo "issue-reviewer/SKILL.md no longer names issue-mode.md — a resolution review routes nowhere"
    false; }
  grep -q 'issue-reviewer' "$pr" || {
    echo "reviewer/SKILL.md no longer names issue-reviewer — a spec review routes nowhere"
    false; }

  local desc
  desc=$(sed -n '/^description:/p' "$pr")
  grep -q 'issue-reviewer' <<<"$desc" || {
    echo "reviewer's description does not name issue-reviewer — routing happens before"
    echo "  any file is read, so a counterpart named only in the body is never seen"
    false; }
}

# The harness's code-review tool can return after the turn that started it, so
# step 7's wait is what holds the PR until those findings land, and the
# orchestrator has to read the author's turn-ending wait as a wait.
@test "git-workflow's self-review waits for the code-review result, and orchestrate reads that wait" {
  local step
  step=$(awk '/^7\. /{inside=1} /^8\. /{exit} inside' \
    "$ROOT/dnbg-workflow/skills/git-workflow/SKILL.md")
  [ -n "$step" ] || { echo "git-workflow/SKILL.md has no step 7"; false; }

  grep -q 'wait for that result before step 8' <<<"$step" || {
    echo "step 7 no longer says to wait for the code-review tool's result"; false; }
  grep -qi 'generated or data files' <<<"$step" || {
    echo "step 7 no longer names the data-only floor"; false; }
  grep -q 'background review' <<<"$step" || {
    echo "step 7 no longer has a dispatched author report its wait on the review"; false; }
  grep -q '/code-review <worktree-path> origin/' <<<"$step" || {
    echo "step 7's /code-review no longer names the worktree path, so a session"
    echo "  working from another repo reviews the wrong diff or none"; false; }
  grep -q 'background review' "$ROOT/dnbg-workflow/skills/orchestrate/SKILL.md" || {
    echo "orchestrate no longer reads an author's wait on a background review as a wait"
    false; }
}

# The closeout issue's comments are a protocol between the orchestrator, who
# posts them, and the reviewer, who reads its round from them: each first line
# closeout.md posts has to be one issue-mode-tracking.md reads, and the
# reverse.
closeout_first_lines() {  # <file> -> each `**Closeout …**` first line it names
  grep -oE '`\*\*Closeout [a-z ]+' "$1" | sed 's/^`//' | sort -u
}

@test "the closeout comments the orchestrator posts are the ones the reviewer reads" {
  local o r
  o=$(closeout_first_lines "$ROOT/dnbg-workflow/skills/orchestrate/references/closeout.md")
  r=$(closeout_first_lines "$ROOT/dnbg-workflow/skills/reviewer/references/issue-mode-tracking.md")
  [ -n "$o" ] || { echo "closeout.md names no closeout comment"; false; }
  [ "$o" = "$r" ] || { echo "closeout.md: [$o] issue-mode-tracking.md: [$r]"; false; }
  grep -qF '**Project review, round <n>: ACCEPTED**' \
    "$ROOT/dnbg-workflow/skills/orchestrate/references/closeout.md" || {
    echo "closeout.md no longer reads the reviewer's verdict line"; false; }
  grep -qF '`**Project review, round <n>: ACCEPTED**`' \
    "$ROOT/dnbg-workflow/skills/reviewer/references/issue-mode-tracking.md" || {
    echo "issue-mode-tracking.md no longer posts the verdict line closeout.md reads"; false; }
}

@test "issue-workflow SKILL.md still points at each of its paths" {
  local skill="$ROOT/dnbg-workflow/skills/issue-workflow/SKILL.md" f
  for f in creating filing claiming project-pickup resolving spec-review-rounds spec-review-wait; do
    [ -f "$ROOT/dnbg-workflow/skills/issue-workflow/references/$f.md" ] || {
      echo "references/$f.md is missing"; false; }
    grep -q "references/$f\.md" "$skill" || {
      echo "issue-workflow/SKILL.md no longer names references/$f.md — that path is unreachable"
      false; }
  done
}

# One design check, in one file: a site that stops citing it stops asking the
# question, and a second copy of the design question is a second owner of it.
@test "every place a design is written, judged or fixed cites the one design check" {
  local skills="$ROOT/dnbg-workflow/skills" f bad=0 copies
  for f in issue-workflow/references/{creating,resolving,spec-review-rounds,tracking-issue}.md \
           issue-reviewer/SKILL.md issue-reviewer/references/rounds.md \
           git-workflow/SKILL.md git-workflow/references/review-findings.md \
           reviewer/SKILL.md; do
    grep -q 'design-check\.md' "$skills/$f" || { echo "$f no longer cites design-check.md"; bad=1; }
  done
  copies=$(grep -rl 'simple and principled' "$skills")
  [ "$copies" = "$skills/issue-workflow/references/design-check.md" ] || {
    echo "the design question belongs in design-check.md alone, found in: $copies"; bad=1; }
  [ "$bad" -eq 0 ]
}

# The finding question is stated where each finding is raised or answered,
# because a pointer to it went unread; design-check.md owns it and says how to
# answer it. The copies are one wording: each site carries it word for word, and
# no file carries a reworded one.
@test "every site that raises or answers a finding states the finding question in the same words" {
  local skills="$ROOT/dnbg-workflow/skills" f bad=0
  local q='For every finding, the first question is whether it points towards a way the design can be improved'
  flat() { tr -s ' \n' '  ' < "$1"; }
  for f in issue-workflow/references/{design-check,resolving,spec-review-rounds}.md \
           git-workflow/SKILL.md git-workflow/references/{review-findings,watch-results}.md \
           issue-reviewer/SKILL.md issue-reviewer/references/rounds.md \
           reviewer/SKILL.md reviewer/references/responding.md; do
    flat "$skills/$f" | grep -qF "$q" || { echo "$f does not state the finding question"; bad=1; }
    flat "$skills/$f" | grep -qF 'Answering a finding' || [ "$f" = issue-workflow/references/design-check.md ] ||
      { echo "$f does not cite \"Answering a finding\""; bad=1; }
  done
  while IFS= read -r f; do
    [ "$(flat "$f" | grep -o 'first question is whether' | wc -l)" -eq \
      "$(flat "$f" | grep -oF "$q" | wc -l)" ] ||
      { echo "$f carries a reworded finding question"; bad=1; }
  done < <(find "$skills" -name '*.md')
  [ "$bad" -eq 0 ]
}

# `verdict=` is answered in three places — pr-verdict.sh, watch-pr.sh's
# level-triggered check, and the round packet — but only the first two can hold a
# copy of the RULE. The packet delegates, so the set stays pinned by the test
# above rather than needing a third arm that would have to be kept in step.
@test "pr-round.sh delegates the verdict rather than carrying a third copy" {
  local f="$ROOT/dnbg-workflow/scripts/pr-round.sh"
  local states
  states=$(verdict_states "$f")
  [ -z "$states" ] || {
    echo "pr-round.sh names verdict states itself: $(echo "$states" | tr '\n' ' ')"
    echo "call pr-verdict.sh instead — tests/coupling.bats pins the set across two files, not three"
    false
  }
  pr_command_lines "$f" | grep -q 'pr-verdict\.sh' || {
    echo "pr-round.sh no longer invokes pr-verdict.sh, so its verdict comes from nowhere"; false; }
  pr_command_lines "$f" | grep -q 'pr-threads\.sh' || {
    echo "pr-round.sh no longer invokes pr-threads.sh"; false; }
}

# The watcher emits the activity it already polled and the packet fetches the
# same thing; a caller reads both, so the objects have to match field for field.
# One sourced definition is what makes that true — spelling the filter inline in
# either file is the drift, and it is silent (the two just disagree).
#
# The selection predicate is pinned, not only the object shape, and it is the half
# that costs data. `watch-pr.sh` counts what it emits in order to set `activity=1`;
# a count filtered differently from the emission prints `activity=1` above an EMPTY
# payload, which a caller told the payload is the conversation reads as nothing
# landed — and it then re-arms with `since_iso` set to now, losing it permanently.
# Deriving both counts from the shared filters is what makes that unreachable, so an
# inline `select(...)` on those fields is the failure to catch.
@test "both activity producers source the shared filters instead of spelling them" {
  local f runlines
  for f in "$ROOT/dnbg-workflow/scripts/watch-pr.sh" \
           "$ROOT/dnbg-workflow/scripts/pr-round.sh"; do
    grep -q 'lib-activity\.sh' "$f" || {
      echo "$(basename "$f") no longer sources lib-activity.sh"; false; }
    # Run lines only: both files have to NAME these fields in prose to explain
    # themselves, and a whole-file grep would read the explanation as the offence.
    runlines=$(grep -v '^[[:space:]]*#' "$f" || true)
    printf '%s\n' "$runlines" | grep -q 'kind: *"' && {
      echo "$(basename "$f") spells an activity object inline — use lib-activity.sh"; false; }
    printf '%s\n' "$runlines" | grep -qE 'select\(\.(submittedAt|createdAt|created_at)' && {
      echo "$(basename "$f") spells an activity predicate inline — use lib-activity.sh"
      echo "a count filtered differently from the emission prints activity=1 over an empty payload"
      false; }
  done
  # And the shared file really does define both, or the greps above pass on a
  # source that supplies nothing.
  local lib="$ROOT/dnbg-workflow/scripts/lib-activity.sh"
  grep -q '^ACTIVITY_JQ_REVIEWS=' "$lib"
  grep -q '^ACTIVITY_JQ_INLINE=' "$lib"
  # The summary is a projection of those two, not a third description of the
  # shape. Spelled anywhere else it drifts from what it claims to be a subset of.
  grep -q '^ACTIVITY_JQ_SUMMARY=' "$lib"
  grep -q 'ACTIVITY_JQ_SUMMARY' "$ROOT/dnbg-workflow/scripts/watch-pr.sh"
}

# The whole-tree fetch is a script for one reason: a failed fetch leaves an EMPTY
# tree, and the caller's next move is usually a repo-wide sweep, where zero hits
# reads as "nothing references it" rather than "nothing was fetched". A fenced
# `gh api .../tarball/... | tar xz` in the prose reports neither failure — a bad
# SHA only fails the pipeline, which nothing downstream reads, and an archive with
# no members lets both sides exit 0 — so re-inlining it silently restores the
# hazard. Catch the re-inlining, not the mention: the prose may describe what the
# script does.
@test "the tree fetch calls fetch-tree.sh rather than piping a tarball inline" {
  local f bad=0
  while IFS= read -r f; do
    pr_command_lines "$f" | grep -qE '/tarball/' && {
      echo "${f#"$ROOT"/} pipes a tarball inline — call fetch-tree.sh, which fails on an empty tree"
      bad=1; }
  done < <(find "$ROOT" -path "$ROOT/.git" -prune -o -name '*.md' -path '*/skills/*' -print)
  [ "$bad" -eq 0 ]

  # The other direction: deleting the call would pass the check above trivially.
  local skill="$ROOT/dnbg-workflow/skills/reviewer/SKILL.md"
  local reads="$ROOT/dnbg-workflow/skills/reviewer/references/reading-the-diff.md"
  pr_command_lines "$reads" | grep -q 'fetch-tree\.sh' || {
    echo "reading-the-diff.md names no tree fetch — the third access mode is unreachable"; false; }
  grep -q 'references/reading-the-diff\.md' "$skill" || {
    echo "reviewer/SKILL.md no longer sends the reader to reading-the-diff.md"; false; }
}

# A stub is a grandchild of the script under test, so it inherits that script's
# environment. Assigning to a name the harness exported keeps the export, and the
# stub then receives the script's internal value in place of the path it expects
# — `cat`s it, fails, and silently serves its default for the rest of the run.
# The test still passes, on a payload nobody chose.
@test "no exported stub variable shares a name a watcher assigns" {
  local bad=0 f v
  for f in "$ROOT"/tests/watch-pr.bats "$ROOT"/tests/watch-issue.bats; do
    [ -f "$f" ] || continue
    for v in $(grep -oE '^[[:space:]]*export [A-Z_]+=' "$f" \
                 | sed 's/.*export //; s/=//' | sort -u); do
      case "$v" in PATH) continue ;; esac
      grep -lE "^[[:space:]]*$v=" "$ROOT"/dnbg-workflow/scripts/watch-*.sh 2>/dev/null \
        | while read -r s; do
            echo "$(basename "$f") exports \$$v, which $(basename "$s") assigns —"
            echo "  the stub will receive the script's value, not the harness's path"
          done | grep . && bad=1
    done
  done
  [ "$bad" = 0 ]
}

# A script that calls `gh` either carries the forge seam — the header marker, whose
# next line says the guard refuses any other forge, and the `FORGE` guard that
# refuses with `unsupported-forge` — or is listed here as GitHub-shaped throughout, so a
# new forge call is one or the other by decision rather than by omission.
GITHUB_ONLY_SCRIPTS="fetch-tree.sh pr-round.sh pr-sources.sh pr-threads.sh pr-verdict.sh reviewer-start.sh setup-check.sh watch-arm.sh watch-pr.sh"
# The role resolver is the seam itself: it reads the forge from the repo it is
# given rather than assuming one, so it needs only the refusal for a forge with
# no backend.
FORGE_DISPATCH_SCRIPTS="as-role.sh"

calls_forge() {  # <script>
  grep -v '^[[:space:]]*#' "$1" | grep -qE '(^|[^[:alnum:]_./-])gh[[:space:]]+[a-z]'
}

# shellcheck disable=SC2016  # the guard is matched as literal text
has_forge_seam() {  # <script>
  grep -A1 'THE FORGE IS ASSUMED TO BE GITHUB' "$1" \
      | grep -qF 'below refuses any other forge' \
    && grep -qF 'FORGE="${FORGE:-github}"' "$1" \
    && grep -qE '\bfail unsupported-forge\b' "$1"
}

forge_seam_problems() {  # <scripts-dir> <github-only list>
  local f name listed
  for f in "$1"/*.sh; do
    name=$(basename "$f")
    case " $2 " in *" $name "*) listed=1 ;; *) listed=0 ;; esac
    case " $FORGE_DISPATCH_SCRIPTS " in *" $name "*)
      grep -qE '\bfail unsupported-forge\b' "$f" \
        || echo "$name picks a forge but never refuses one with unsupported-forge"
      continue ;;
    esac
    if [ "$listed" = 1 ]; then
      calls_forge "$f" || echo "$name is listed GitHub-only but calls no forge"
      ! has_forge_seam "$f" || echo "$name carries the forge seam — take it off the GitHub-only list"
    elif calls_forge "$f" && ! has_forge_seam "$f"; then
      echo "$name calls gh without the forge marker and FORGE guard, and is not listed GitHub-only"
    fi
  done
  for name in $2; do
    [ -f "$1/$name" ] || echo "$name is listed GitHub-only but does not exist"
  done
}

@test "every script that calls the forge carries the forge seam or is listed GitHub-only" {
  run forge_seam_problems "$ROOT/dnbg-workflow/scripts" "$GITHUB_ONLY_SCRIPTS"
  [ -z "$output" ] || { echo "$output"; false; }
}

@test "a forge-calling script with neither the seam nor a listing is caught" {
  local d="$BATS_TEST_TMPDIR/scripts"; mkdir -p "$d"
  sed '/THE FORGE IS ASSUMED TO BE GITHUB/d' \
    "$ROOT/dnbg-workflow/scripts/issue-diff.sh" > "$d/issue-diff.sh"
  run forge_seam_problems "$d" ""
  [[ "$output" == *"issue-diff.sh calls gh without the forge marker"* ]]

  cp "$ROOT/dnbg-workflow/scripts/issue-diff.sh" "$d/issue-diff.sh"
  run forge_seam_problems "$d" "issue-diff.sh gone.sh"
  [[ "$output" == *"issue-diff.sh carries the forge seam"* ]]
  [[ "$output" == *"gone.sh is listed GitHub-only but does not exist"* ]]
}

# The watch arm contract (watch-issue.sh's header): a re-arm runs the
# `── re-arm ──` line the watch printed, and a first arm takes `since` from the
# caller's last action under the first-arm rule. Neither half reads the clock at
# arm time, and nothing but a reviewer reading prose stops a site that says
# otherwise, so this reads every skill for the two shapes a wrong site takes.
#
# arm_violations <file>... prints `<file>:<line>: <why>` per violation:
#   - a fenced block invoking a watcher that reads the clock, or a paragraph
#     telling the reader to stamp `since` from it, which is a first arm stamped
#     at arm time;
#   - a paragraph telling the reader to spawn, arm or re-arm a watch that names
#     neither the printed re-arm line nor the first-arm rule, which is a re-arm
#     left to the reader to compose. That catches a site naming no timestamp at
#     all ("spawn a fresh background poll"), where a grep for the clock cannot.
#     The pointer to the first-arm rule is what marks a first arm, so the
#     exception costs the skills no markup.
arm_violations() {  # <file>...
  awk '
    function flush() {
      if (para != "" && tolower(para) ~ ARM && para !~ /── re-arm ──|re-arm line|first-arm rule/)
        printf "%s:%d: arms a watch without naming the printed re-arm line or the first-arm rule\n", pfile, pstart
      if (para ~ /date -u|arm time/ && tolower(para) ~ /since|first arm/)
        printf "%s:%d: stamps since from the clock\n", pfile, pstart
      para = ""
    }
    function flushfence() {
      if (fence ~ /watch-(pr|issue)\.sh/ && fence ~ /\$\(date /)
        printf "%s:%d: a watcher block reads the clock\n", FILENAME, fstart
      fence = ""
    }
    BEGIN {
      ARM = "(spawn|re-arm|arm)(s|ed)? (it|them|(the|a|one) (fresh |new |second )?(background )?(issue |pr |set |merge )?(watch|watcher|wait|poll)|`?watch-(pr|issue)\\.sh)"
    }
    FNR == 1 { flush(); infence = 0 }
    /^[[:space:]]*```/ {
      if (infence) { infence = 0; flushfence() } else { flush(); infence = 1; fstart = FNR; fence = "" }
      next
    }
    infence { fence = fence "\n" $0; next }
    /^[[:space:]]*$/ { flush(); next }
    # FNR == 1 flushes the last file'"'"'s final paragraph after FILENAME has moved on.
    { if (para == "") { pstart = FNR; pfile = FILENAME }; para = para " " $0 }
    END { flush() }
  ' "$@"
}

@test "every watch arm in the skills follows the re-arm contract" {
  run arm_violations $(find "$ROOT/dnbg-workflow/skills" -name '*.md' | sort)
  echo "$output"
  [ -z "$output" ]
}

@test "a re-arm that names no timestamp at all is caught" {
  printf '%s\n' "After pushing the fix, spawn a fresh background poll on the new head." \
    > "$BATS_TEST_TMPDIR/site.md"
  run arm_violations "$BATS_TEST_TMPDIR/site.md"
  [[ "$output" == *"site.md:1: arms a watch"* ]]
}

@test "a violation in a file's last paragraph is reported under that file" {
  printf '%s\n' "Then spawn a fresh background poll." > "$BATS_TEST_TMPDIR/first.md"
  printf '%s\n' "Nothing to see." > "$BATS_TEST_TMPDIR/second.md"
  run arm_violations "$BATS_TEST_TMPDIR/first.md" "$BATS_TEST_TMPDIR/second.md"
  [[ "$output" == *"first.md:1: arms a watch"* ]]
  [[ "$output" != *"second.md"* ]]
}

@test "a first arm stamped from the clock is caught" {
  cat > "$BATS_TEST_TMPDIR/site.md" <<'MD'
Spawn the wait under the first-arm rule:

```bash
watch-issue.sh o/r 1 --role=author --since="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
```
MD
  run arm_violations "$BATS_TEST_TMPDIR/site.md"
  [[ "$output" == *"site.md:3: a watcher block reads the clock"* ]]
}

@test "a first arm told in prose to read the clock is caught" {
  printf '%s\n' 'Record a timestamp (`date -u +%Y-%m-%dT%H:%M:%SZ` on the first arm only).' \
    > "$BATS_TEST_TMPDIR/site.md"
  run arm_violations "$BATS_TEST_TMPDIR/site.md"
  [[ "$output" == *"site.md:1: stamps since from the clock"* ]]
}

@test "a first arm that names the rule and a re-arm that names the line both pass" {
  cat > "$BATS_TEST_TMPDIR/site.md" <<'MD'
Spawn the wait, with `--since` per the first-arm rule:

```bash
watch-issue.sh o/r 1 --role=author --since=<when you posted the response>
```

On `IDLE`, re-arm the watch from the `── re-arm ──` line it printed.
MD
  run arm_violations "$BATS_TEST_TMPDIR/site.md"
  [ -z "$output" ]
}

# An orchestrator's subagents share its scratchpad, so a body drafted at a name
# the agent chose there, or found again by listing it, can be a sibling's text
# published as its own. Every site that reads a drafted body file therefore
# names it as a placeholder and says, in its own paragraph or the one leading
# into its fenced block, that it is in the agent's draft directory, which only
# that agent writes (git-workflow's references/draft-files.md).
#
# draft_file_violations <file>... prints `<file>:<line>: <why>` per violation.
# A site is `--body-file`, gh's `-F <file>` short form, `--input`, `body=@` or
# jq's `--rawfile <name>`, with its argument; `--input -` reads stdin and `-F key=value` sets a field, so
# neither is one. An argument that is neither a `<placeholder>` nor a shell
# variable is a fixed name. A fenced block's lead-in is the paragraph right
# before it, so a block straight after another block has none.
draft_file_violations() {  # <file>...
  awk '
    function check(line, n, ctx,    s, tok, arg) {
      s = line
      while (match(s, /(--body-file|--input|--rawfile [A-Za-z_][A-Za-z_0-9]* |body=@|(^|[ `(])-F )[ =]?(<[^>]*>|[^ `\047")]*)/)) {
        tok = substr(s, RSTART, RLENGTH); s = substr(s, RSTART + RLENGTH)
        arg = tok; sub(/^.*(--body-file|--input|--rawfile [A-Za-z_][A-Za-z_0-9]* |body=@|-F )[ =]?/, "", arg)
        if (arg == "-" || (tok ~ /-F $/) || arg ~ /=/) continue
        if (arg != "" && arg !~ /^<[^>]+>$/ && arg !~ /^"?\$/)
          printf "%s:%d: names a fixed draft file (%s)\n", file, n, arg
        if (ctx !~ /draft directory/)
          printf "%s:%d: does not say the body file is in the draft directory\n", file, n
      }
    }
    function flush(    i) {
      for (i = 1; i <= pn; i++) check(pline[i], pnum[i], para)
      if (pn) prev = para
      para = ""; pn = 0
    }
    function flushfence(    i) {
      for (i = 1; i <= fn; i++) check(fline[i], fnum[i], fence " " prev)
      fence = ""; fn = 0; prev = ""
    }
    FNR == 1 { flush(); flushfence(); infence = 0; prev = ""; file = FILENAME }
    /^[[:space:]]*```/ {
      if (infence) { infence = 0; flushfence() } else { flush(); infence = 1 }
      next
    }
    infence { fence = fence " " $0; fline[++fn] = $0; fnum[fn] = FNR; next }
    /^[[:space:]]*$/ { flush(); next }
    { para = para " " $0; pline[++pn] = $0; pnum[pn] = FNR }
    END { flush(); flushfence() }
  ' "$@"
}

@test "every body-file site in the plugin's prose names a draft-directory file" {
  run draft_file_violations $(find "$ROOT/dnbg-workflow" -name '*.md' | sort)
  echo "$output"
  [ -z "$output" ]
}

@test "a body-file site written with a fixed name is caught" {
  printf '%s\n' 'Draft it in a file in your draft directory, then run `gh pr edit 12 --body-file pr-body.md`.' \
    > "$BATS_TEST_TMPDIR/site.md"
  run draft_file_violations "$BATS_TEST_TMPDIR/site.md"
  [[ "$output" == *"site.md:1: names a fixed draft file (pr-body.md)"* ]]
}

@test "a fenced body-file site that never names the draft directory is caught" {
  cat > "$BATS_TEST_TMPDIR/site.md" <<'MD'
Write the body back:

```bash
gh issue edit 3 --body-file <file>
```
MD
  run draft_file_violations "$BATS_TEST_TMPDIR/site.md"
  [[ "$output" == *"site.md:4: does not say the body file is in the draft directory"* ]]
}

@test "a draft-directory placeholder site and a stdin --input both pass" {
  cat > "$BATS_TEST_TMPDIR/site.md" <<'MD'
Write the body to a file in your draft directory first:

```bash
gh api repos/o/r/issues/1/comments -F body=@<path>
```

Pipe the payload in:

```bash
jq -n '{}' | gh api repos/o/r/pulls/1/reviews --input -
```
MD
  run draft_file_violations "$BATS_TEST_TMPDIR/site.md"
  [ -z "$output" ]
}

@test "a --rawfile body named by a fixed file is caught" {
  printf '%s\n' 'Write it in a file in your draft directory, then `jq -n --rawfile body review.md`.' \
    > "$BATS_TEST_TMPDIR/site.md"
  run draft_file_violations "$BATS_TEST_TMPDIR/site.md"
  [[ "$output" == *"site.md:1: names a fixed draft file (review.md)"* ]]
}

# A dispatched agent finds its draft directory only on its prompt's `Your draft
# directory:` line, so every paragraph that dispatches one of the plugin's agents
# says to give it that line.
dispatch_violations() {  # <file>...
  awk '
    function flush() {
      if (para ~ /dnbg-workflow:(author|reviewer)-orchestrated/ && para !~ /draft directory/)
        printf "%s:%d: dispatches an agent without its draft directory line\n", file, start
      para = ""; start = 0
    }
    FNR == 1 { flush(); file = FILENAME }
    /^[[:space:]]*$/ { flush(); next }
    { if (!start) start = FNR; para = para " " $0 }
    END { flush() }
  ' "$@"
}

@test "every dispatch of a dnbg-workflow agent names its draft directory" {
  run dispatch_violations $(find "$ROOT/dnbg-workflow/skills" -name '*.md' | sort)
  echo "$output"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a dispatch paragraph with no draft directory line is caught" {
  printf '%s\n' 'Dispatch it as `dnbg-workflow:reviewer-orchestrated`, in the background.' \
    > "$BATS_TEST_TMPDIR/site.md"
  run dispatch_violations "$BATS_TEST_TMPDIR/site.md"
  [[ "$output" == *"site.md:1: dispatches an agent without its draft directory line"* ]]
}

# An inline `--arg body "<…>"` breaks the shell command on the first apostrophe
# or newline in a finding, and a payload with no `commit_id` attaches the verdict
# to whatever HEAD is when the POST lands, not the one that was read. What the
# script posts is pinned in tests/post-review.bats.
@test "reviewer posts a review only through post-review.sh, with flags the script takes" {
  local skill="$ROOT/dnbg-workflow/skills/reviewer/SKILL.md" script="$ROOT/dnbg-workflow/scripts/post-review.sh" flag f
  local call; call=$(pr_command_lines "$skill" | grep -A3 'scripts/post-review\.sh"')
  for flag in sha event body inline stamp round-dir; do
    grep -q -- "--$flag=" <<<"$call" || { echo "reviewer/SKILL.md's call has no --$flag"; return 1; }
    grep -q -- "^ *--$flag=\*)" "$script" || { echo "post-review.sh takes no --$flag"; return 1; }
  done
  for f in "$ROOT"/dnbg-workflow/skills/reviewer/*.md "$ROOT"/dnbg-workflow/skills/reviewer/references/*.md \
           "$ROOT"/dnbg-workflow/agents/reviewer-orchestrated.md; do
    if pr_command_lines "$f" | grep -nE -- '--arg body|gh pr review |/reviews.* --input'; then
      echo "${f#"$ROOT"/} posts a review without post-review.sh"; return 1
    fi
  done
}

@test "each post-review.sh result has its branch in reviewer/SKILL.md" {
  local skill="$ROOT/dnbg-workflow/skills/reviewer/SKILL.md" r
  for r in 'result=OK' 'result=HEAD_MOVED' 'reason=server' 'reason=wrong-login' 'reason=bad-line' 'reason=role'; do
    grep -q "^- \*\*\`$r" "$skill" || { echo "no branch for $r"; return 1; }
  done
}

@test "a short-form -F file, a multi-word placeholder and the file it is in are read right" {
  printf '%s\n' 'Post it with `gh pr comment 4 -F review.md`.' > "$BATS_TEST_TMPDIR/a.md"
  cat > "$BATS_TEST_TMPDIR/b.md" <<'MD'
Write the body in a file in your draft directory, then run
`gh issue edit 3 --body-file <draft path>` and `gh api x -F per_page=100`.
MD
  run draft_file_violations "$BATS_TEST_TMPDIR/a.md" "$BATS_TEST_TMPDIR/b.md"
  [[ "$output" == *"a.md:1: names a fixed draft file (review.md)"* ]]
  [[ "$output" != *"b.md"* ]]
}

@test "a block straight after another block, or left unclosed, is still checked" {
  cat > "$BATS_TEST_TMPDIR/site.md" <<'MD'
Write the body to a file in your draft directory first:

```bash
gh api repos/o/r/issues/1/comments -F body=@<path>
```
```bash
gh issue edit 3 --body-file <file>
```

```bash
gh pr edit 3 --body-file <file>
MD
  run draft_file_violations "$BATS_TEST_TMPDIR/site.md"
  [[ "$output" == *"site.md:7: does not say"* ]]
  [[ "$output" == *"site.md:11: does not say"* ]]
  [[ "$output" != *"site.md:4:"* ]]
}

# A headless session stops a background command at its Bash `timeout`, 600 s
# when none is passed, and a watch stopped that way prints no result line. So
# every spawn site has to pass one, and lib-poll.sh's WINDOW_CEILING, the most a
# run lasts before its settle, has to fit inside it with the settle to spare.
#
# spawn_timeouts <file>... prints `<file>:<line>: <ms>` per fenced block that
# invokes a watcher, `<ms>` being the `timeout: <ms>` named in that block or in
# the paragraph leading into it, or `none`.
spawn_timeouts() {  # <file>...
  awk '
    function flushfence(    ctx, ms) {
      if (fence ~ /watch-(pr|issue)\.sh/) {
        ctx = lead " " fence; ms = "none"
        if (match(ctx, /timeout: [0-9]+/)) ms = substr(ctx, RSTART + 9, RLENGTH - 9)
        printf "%s:%d: %s\n", FILENAME, fstart, ms
      }
      fence = ""; lead = ""; para = ""; last = ""
    }
    FNR == 1 { infence = 0; lead = ""; para = ""; last = ""; fence = "" }
    /^[[:space:]]*```/ {
      if (infence) { infence = 0; flushfence() } else { infence = 1; fstart = FNR; lead = (para != "") ? para : last }
      next
    }
    infence { fence = fence " " $0; next }
    /^[[:space:]]*$/ { if (para != "") last = para; para = ""; next }
    { para = para " " $0 }
  ' "$@"
}

@test "every watch spawn site passes the same timeout, and the ceiling fits inside it" {
  local sites ms ceiling settle
  sites=$(spawn_timeouts $(find "$ROOT/dnbg-workflow/skills" -name '*.md' | sort))
  echo "$sites"
  [ -n "$sites" ] || { echo "no spawn sites found — the extractor broke"; false; }
  [ -z "$(grep ': none$' <<<"$sites")" ] || { echo "a spawn site passes no timeout"; false; }
  ms=$(sed 's/.*: //' <<<"$sites" | sort -u)
  [ "$(wc -l <<<"$ms")" -eq 1 ] || { echo "spawn sites disagree on the timeout: $ms"; false; }

  ceiling=$(sed -n 's/^WINDOW_CEILING=\${WINDOW_CEILING:-\([0-9]*\)}$/\1/p' "$ROOT/dnbg-workflow/scripts/lib-poll.sh")
  settle=$(sed -n 's/^SETTLE_MAX=\${SETTLE_MAX:-\([0-9]*\)}$/\1/p' \
    "$ROOT/dnbg-workflow/scripts/watch-pr.sh" "$ROOT/dnbg-workflow/scripts/watch-issue.sh" | sort -n | tail -1)
  [ -n "$ceiling" ] && [ -n "$settle" ] || { echo "could not read WINDOW_CEILING or SETTLE_MAX"; false; }
  [ $(( (ceiling + settle) * 1000 )) -lt "$ms" ] || {
    echo "WINDOW_CEILING ${ceiling}s + SETTLE_MAX ${settle}s does not fit in timeout: $ms"; false; }
}

@test "a spawn site whose lead-in names no timeout is caught" {
  cat > "$BATS_TEST_TMPDIR/site.md" <<'MD'
Some other command takes `timeout: 7200000`.

Spawn it in the background:

```bash
watch-pr.sh o/r 1 --role=author
```

Then, with `timeout: 7200000`:

```bash
watch-issue.sh o/r 1 --role=author --since=<when you posted>
```
MD
  run spawn_timeouts "$BATS_TEST_TMPDIR/site.md"
  [[ "$output" == *"site.md:5: none"* ]]
  [[ "$output" == *"site.md:11: 7200000"* ]]
}

# A run also ends at lib-poll.sh's wall-clock WINDOW_CEILING, which a long suspend
# reaches whatever the window, so any IDLE handler can see `window_left=`. A
# handler that does not name it reads a cut-short run as an empty window, and
# the author's and merge-stage handlers stop watching on one.
@test "every skill file with an IDLE handler says what window_left= means" {
  local f bad=0
  for f in $(grep -rlE '^[[:space:]]*- \*\*`(result=)?IDLE|bare `result=IDLE`' "$ROOT/dnbg-workflow/skills"); do
    grep -q 'window_left=' "$f" || { echo "${f#"$ROOT"/} handles IDLE but never names window_left="; bad=1; }
  done
  [ "$bad" -eq 0 ]
}

# Several agents watch one PR, so a pattern kill reaches another agent's watch.
# The rule against it is the only `pkill` these files may carry: an example of
# the pattern form anywhere else is one an executor can copy.
@test "under agents/ and orchestrate/, every pkill is the rule forbidding it" {
  local rule='never with `pkill -f`' f others
  for f in "$ROOT"/dnbg-workflow/agents/author-orchestrated.md \
           "$ROOT"/dnbg-workflow/agents/reviewer-orchestrated.md \
           "$ROOT"/dnbg-workflow/skills/orchestrate/SKILL.md; do
    grep -q "$rule" "$f" || {
      echo "$(basename "$f") no longer says to stop background tasks by id"; false; }
  done
  others=$(grep -rn pkill "$ROOT"/dnbg-workflow/agents "$ROOT"/dnbg-workflow/skills/orchestrate \
    | grep -v "$rule" || true)
  [ -z "$others" ] || { echo "a pkill outside the rule:"; echo "$others"; false; }
}

# An orchestrated author's unpushed work is the one state a restarted
# orchestrator cannot see, so the author pushes before its self-review and the
# orchestrator's dispatch names the pushed branch and any worktree left on it.
@test "the orchestrated author pushes before its self-review, and orchestrate continues that branch" {
  local author="$ROOT/dnbg-workflow/agents/author-orchestrated.md"
  local orch="$ROOT/dnbg-workflow/skills/orchestrate/SKILL.md" prompt
  grep -q 'open the draft PR as soon as the first commit exists' "$author" || {
    echo "author-orchestrated.md no longer opens the draft PR at the first commit"; false; }
  grep -q 'before the self-review' "$author" || {
    echo "author-orchestrated.md no longer puts the push before the self-review"; false; }
  grep -q 'headRefName' "$ROOT/dnbg-workflow/skills/orchestrate/references/predecessor.md" || {
    echo "predecessor.md's 'What step 3 found' no longer reads the PR's branch"; false; }
  grep -q 'references/predecessor\.md`, "What step 3 found"' "$orch" || {
    echo "orchestrate step 3 no longer sends an open PR to predecessor.md's 'What step 3 found'"; false; }
  prompt=$(dispatch_prompt author --issue=https://github.com/o/r/issues/1 \
    --pr=https://github.com/o/r/pull/5 --branch=feat --worktree=/w/feat)
  grep -q 'pull/5.* on its branch feat' <<<"$prompt" && grep -q 'worktree.* /w/feat' <<<"$prompt" || {
    echo "orchestrate's dispatch prompt no longer names the PR's branch and the predecessor's worktree"; false; }
}

# A child orchestrated on its own writes its decisions only as `Decision log:`
# comments on itself, and the parent's orchestrator collects them by their first
# line. A collector filtering on another prefix than the one triage.md writes
# collects nothing, silently.
row_prefix() {  # <triage.md> -> the text before the first placeholder in the row's first line
  awk '/^## The row/ { s = 1 } s && /^```/ { getline; print; exit }' "$1" | sed 's/<.*//'
}

collector_prefixes() {  # <file> -> each prefix the file filters comments on, quoted prompts included
  sed 's/^>[[:space:]]*//' "$1" | tr -s '\n ' ' ' | grep -o 'first line starts with `[^`]*`' | sed 's/^[^`]*`//; s/`$//'
}

@test "the decision-log collectors filter on the prefix triage.md's row starts with" {
  local refs="$ROOT/dnbg-workflow/skills/orchestrate/references" prefix f found
  prefix=$(row_prefix "$refs/triage.md")
  [ -n "$prefix" ] || { echo "no row fence found under triage.md's '## The row'"; false; }
  for f in multi-issue.md; do
    found=$(collector_prefixes "$refs/$f")
    [ -n "$found" ] || { echo "$f names no collector prefix"; false; }
    [ "$(sort -u <<<"$found")" = "$prefix" ] || {
      echo "$f filters on '$found', not triage.md's '$prefix'"; false; }
  done
}

# A subagent that died on an API or usage-limit error is resumed, keeping its
# context; a replacement author learns the dead one's unpushed commits from its
# prompt, since they are not on the forge.
@test "orchestrate resumes a dead agent, and its replacement's prompt names the unpushed commits" {
  local orch="$ROOT/dnbg-workflow/skills/orchestrate/SKILL.md" prompt
  local dead="$ROOT/dnbg-workflow/skills/orchestrate/references/predecessor.md"
  grep -q '^\*\*An agent died on an error\*\*' "$orch" && grep -q 'references/predecessor\.md' "$orch" || {
    echo "orchestrate no longer points at its handling of an agent that died on an error"; false; }
  grep -q '^\*\*An agent died on an error\*\*' "$dead" && grep -q 'Resume it with `SendMessage`' "$dead" || {
    echo "predecessor.md no longer resumes an agent that died on an error"; false; }
  prompt=$(dispatch_prompt author --issue=https://github.com/o/r/issues/1 --worktree=/w \
    --unpushed=abc123 --answering=https://github.com/o/r/pull/5#pullrequestreview-9)
  grep -q 'unpushed commits.*abc123' <<<"$prompt" && grep -q 'pullrequestreview-9' <<<"$prompt" || {
    echo "orchestrate's dispatch prompt no longer carries a dead author's unpushed commits and review round"; false; }
}

# `work-summary` carries its own copy of the delegated-mode rule, because the
# `dnbg-work-summary` plugin cannot reach `issue-workflow/references/delegated.md`.
# The copy is worded for a recap, which has no issue or PR to post a question on,
# so the two are not compared byte for byte. What is pinned is the rule's
# load-bearing phrases: each must appear in the rule and in the copy, so a change
# to one of them on either side fails here and sends someone to check the other.
DELEGATED_RULE="$ROOT/dnbg-workflow/skills/issue-workflow/references/delegated.md"
DELEGATED_COPY="$ROOT/dnbg-work-summary/skills/work-summary/SKILL.md"
DELEGATED_PHRASES=(
  'Without `AskUserQuestion`'
  'take the default'
  'Never choose silently'
  'end the turn with the question as your report'
)
# The copy is the one paragraph of SKILL.md that names itself a copy. Matching the
# whole file would let the phrases' other uses there, such as the time-zone
# prompt's "Without `AskUserQuestion`", stand in for a copy that lost them.
DELEGATED_COPY_MARKER='A copy of the rule in'

delegated_copy_paragraph() {  # <SKILL.md>
  awk -v RS= -v m="$DELEGATED_COPY_MARKER" 'index($0, m)' "$1"
}

# Whitespace collapsed, so a phrase that wraps across a line break still matches.
delegated_collapsed() {  # stdin
  tr -s '[:space:]' ' '
}

delegated_copy_agrees() {  # <delegated.md> <work-summary SKILL.md>
  local rule copy p missing=0
  rule=$(delegated_collapsed < "$1")
  copy=$(delegated_copy_paragraph "$2" | delegated_collapsed)
  [ -n "$copy" ] || {
    echo "no paragraph in $2 says '$DELEGATED_COPY_MARKER'"
    return 1
  }
  for p in "${DELEGATED_PHRASES[@]}"; do
    [[ "$rule" == *"$p"* ]] || { echo "'$p' is missing from $1"; missing=1; }
    [[ "$copy" == *"$p"* ]] || { echo "'$p' is missing from the copy in $2"; missing=1; }
  done
  [ "$missing" -eq 0 ] || {
    echo "the delegated-mode rule and work-summary's copy of it must both carry each phrase"
    return 1
  }
}

@test "work-summary's copy of the delegated-mode rule carries the rule's phrases" {
  run delegated_copy_agrees "$DELEGATED_RULE" "$DELEGATED_COPY"
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "removing any one phrase from the rule, or from the copy's paragraph, is caught" {
  local p text rule="$BATS_TEST_TMPDIR/rule.md" copy="$BATS_TEST_TMPDIR/copy.md"
  for p in "${DELEGATED_PHRASES[@]}"; do
    text=$(delegated_collapsed < "$DELEGATED_RULE")
    printf '%s\n' "${text//"$p"/}" > "$rule"
    run delegated_copy_agrees "$rule" "$DELEGATED_COPY"
    [ "$status" -ne 0 ] || { echo "removing '$p' from the rule passed"; false; }
    [[ "$output" == *"'$p' is missing from $rule"* ]] || {
      echo "removing '$p' from the rule did not name it: $output"; false; }

    # Only the copy's paragraph is edited, so the phrase's uses elsewhere in
    # SKILL.md stay and the check has to be scoped to see it gone.
    awk -v RS= -v ORS='\n\n' -v m="$DELEGATED_COPY_MARKER" -v p="$p" '
      index($0, m) { gsub(/[[:space:]]+/, " "); i = index($0, p)
                     if (i) $0 = substr($0, 1, i - 1) substr($0, i + length(p)) }
      { print }' "$DELEGATED_COPY" > "$copy"
    run delegated_copy_agrees "$DELEGATED_RULE" "$copy"
    [ "$status" -ne 0 ] || { echo "removing '$p' from the copy passed"; false; }
    [[ "$output" == *"'$p' is missing from the copy in $copy"* ]] || {
      echo "removing '$p' from the copy did not name it: $output"; false; }
  done
}

# project-status hands the operator a prompt to paste, and that prompt only works
# if it fires the skill it is meant for. Each prompt's verb is matched against
# the description of the skill that owns it, since routing reads descriptions
# before any file.
@test "every prompt project-status gives fires the skill it names" {
  local status="$ROOT/dnbg-workflow/skills/project-status/SKILL.md"
  local prompts verb owner desc bad=0 n=0
  prompts=$(grep -E '^\| `[a-z-]+` \|' "$status" | grep -oE '`[a-z ]+ <URL>[^`]*`' | tr -d '`')
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    n=$((n + 1)); verb=${p%% *}
    case "$verb" in
      orchestrate) owner=orchestrate; want='"orchestrate <issue URL>"' ;;
      resolve)     owner=issue-workflow; want='"resolve ' ;;
      decompose)   owner=issue-workflow; want='decompose an accepted tracking issue' ;;
      answer)      owner=issue-workflow; want="answering a reviewer's findings on an issue body" ;;
      # A bare "review <URL>" is a question for the operator (reviewer's
      # description), so the prompt has to carry "as a spec".
      review)      owner=issue-reviewer; want='as a spec'
                   [[ "$p" == *"as a spec"* ]] || { echo "'$p' is a bare review"; bad=1; } ;;
      *) echo "prompt '$p' has no owning skill in this test"; bad=1; continue ;;
    esac
    desc=$(sed -n '/^description:/p' "$ROOT/dnbg-workflow/skills/$owner/SKILL.md")
    grep -qF "$want" <<<"$desc" || { echo "$owner's description lost '$want', which '$p' relies on"; bad=1; }
  done <<<"$prompts"
  [ "$n" -ge 5 ] || { echo "found only $n prompts — the extractor broke"; false; }
  [ "$bad" -eq 0 ]
}

@test "every next and ERROR reason issue-stage emits is one project-status reads" {
  local src="$ROOT/dnbg-workflow/scripts/issue-stage.sh"
  local status="$ROOT/dnbg-workflow/skills/project-status/SKILL.md"
  local nexts reasons x bad=0
  nexts=$(sed -nE 's/.*say [a-z"$A-Z]+ [a-z-]+ ([a-z-]+) .*/\1/p' "$src" | sort -u)
  [ "$(grep -c . <<<"$nexts")" -ge 5 ] || { echo "found only: $nexts — the extractor broke"; false; }
  for x in $nexts; do
    grep -qE "^\| \`$x\` \|" "$status" || { echo "project-status has no row for next=$x"; bad=1; }
  done
  reasons=$(grep -oE '\bfail [a-z-]+' "$src" | sed 's/^fail //' | sort -u)
  for x in $reasons unsupported-forge; do
    grep -qF "\`$x\`" "$status" || { echo "project-status does not name ERROR reason '$x'"; bad=1; }
    sed -n '/^# Exactly one/,/^set -euo/p' "$src" | grep -qE "(^|[^a-z-])${x}([^a-z-]|\$)" || {
      echo "$(basename "$src") emits '$x' but its header does not declare it"; bad=1; }
  done
  [ "$bad" -eq 0 ]
}

# The one-issue-or-project rule in creating.md fires on any of three tests. A
# test dropped from the section stops the rule firing on that property, and no
# other check would notice.
PROJECT_TESTS_FILE="$ROOT/dnbg-workflow/skills/issue-workflow/references/creating.md"
PROJECT_TESTS_HEADING='### Is this one issue or a project?'
PROJECT_TESTS=('more than one PR' 'stable IDs' 'no single PR can run')

project_tests_section() {  # <creating.md> -> the section, collapsed to one line
  awk -v h="$PROJECT_TESTS_HEADING" '$0 == h { s = 1; next } s && /^##/ { exit } s' "$1" \
    | tr -s '\n ' ' '
}

project_tests_present() {  # <creating.md>
  local section p missing=0
  section=$(project_tests_section "$1")
  [ -n "$section" ] || { echo "no '$PROJECT_TESTS_HEADING' section in $1"; return 1; }
  for p in "${PROJECT_TESTS[@]}"; do
    [[ "$section" == *"$p"* ]] || { echo "'$p' is missing from the section in $1"; missing=1; }
  done
  return "$missing"
}

@test "creating.md's one-issue-or-project section carries all three tests" {
  run project_tests_present "$PROJECT_TESTS_FILE"
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "removing any one of the three tests from the section is caught" {
  local p section copy="$BATS_TEST_TMPDIR/creating.md"
  section=$(project_tests_section "$PROJECT_TESTS_FILE")
  for p in "${PROJECT_TESTS[@]}"; do
    # Removed from the collapsed section, so a phrase wrapped across lines goes too.
    printf '%s\n%s\n' "$PROJECT_TESTS_HEADING" "${section//"$p"/}" > "$copy"
    run project_tests_present "$copy"
    [ "$status" -ne 0 ] || { echo "removing '$p' passed"; false; }
    [[ "$output" == *"'$p' is missing"* ]] || { echo "removing '$p' did not name it: $output"; false; }
  done
}

# The resolver's configuration refusals, each of which the reviewer is told how
# to repair. The other `fail` reasons in as-role.sh are argument errors,
# operator-tier errors, or `bad-config`, a variable in the operator's own
# environment, none of them states a reviewer repairs, so they are not listed.
REVIEWER_REFUSALS=(not-configured credential shared-identity no-login)

# Each refusal must be a list entry of its own in post-errors.md's "Refusals",
# where its remedy is, and a reason as-role.sh can still fail with.
reviewer_refusals_handled() {  # <reviewer post-errors.md> <as-role.sh>
  local section r missing=0
  section=$(awk '/^## Refusals$/{inside=1; next} inside && /^## /{exit} inside' "$1")
  [ -n "$section" ] || { echo "no '## Refusals' section in $1"; return 1; }
  for r in "${REVIEWER_REFUSALS[@]}"; do
    grep -qF -- "- **\`$r\`**" <<<"$section" \
      || { echo "'Refusals' has no entry for refusal '$r'"; missing=1; }
    grep -qE "\bfail $r\b" "$2" \
      || { echo "as-role.sh no longer fails with '$r'"; missing=1; }
  done
  return "$missing"
}

@test "reviewer's post-errors.md handles each configuration refusal as-role.sh emits" {
  run reviewer_refusals_handled "$ROOT/dnbg-workflow/skills/reviewer/references/post-errors.md" \
    "$ROOT/dnbg-workflow/scripts/as-role.sh"
  echo "$output"
  [ "$status" -eq 0 ]
  # The refusals are reachable only through "Post as the bot"'s pointer.
  awk '/^## Post as the bot$/{inside=1; next} inside && /^## /{exit} inside' \
    "$ROOT/dnbg-workflow/skills/reviewer/SKILL.md" | grep -q 'references/post-errors\.md' || {
    echo "reviewer/SKILL.md's 'Post as the bot' no longer sends a refusal to post-errors.md"; false; }
}

@test "a refusal missing from post-errors.md, or from as-role.sh, is caught" {
  local r skill="$ROOT/dnbg-workflow/skills/reviewer/references/post-errors.md"
  local script="$ROOT/dnbg-workflow/scripts/as-role.sh"
  for r in "${REVIEWER_REFUSALS[@]}"; do
    grep -vF -- "- **\`$r\`**" "$skill" > "$BATS_TEST_TMPDIR/post-errors.md"
    run reviewer_refusals_handled "$BATS_TEST_TMPDIR/post-errors.md" "$script"
    [ "$status" -ne 0 ] && [[ "$output" == *"no entry for refusal '$r'"* ]] \
      || { echo "dropping the '$r' entry was not caught: $output"; false; }
    perl -pe "s/\\bfail \Q$r\E\\b/fail renamed-$r/g" "$script" > "$BATS_TEST_TMPDIR/as-role.sh"
    run reviewer_refusals_handled "$skill" "$BATS_TEST_TMPDIR/as-role.sh"
    [ "$status" -ne 0 ] && [[ "$output" == *"no longer fails with '$r'"* ]] \
      || { echo "dropping 'fail $r' was not caught: $output"; false; }
  done
}

# A reviewer in its own session hands over an APPROVE on report.md's closing
# line. The merge command is the author's to compose from the merge state, which
# the reviewer never reads, so a merge example in the closing-line contract or
# in the always-on rule saying when it owes a move, or a reviewer handoff that
# stops ending on Done, has the reviewer tell the operator to merge.
CLOSING_FILE="$ROOT/dnbg-workflow/skills/findings-review/references/report.md"
CLOSING_HEADING='## The closing line'
RULES_FILE="$ROOT/dnbg-workflow/always-on-rules.md"
NOTIFY_HEADING='## Notify when the operator owes an action'
HANDOFF_FILE="$ROOT/dnbg-workflow/skills/reviewer/references/watch.md"
HANDOFF_HEADING='## Report the review'
HANDOFF_DONE='the handoff turn ends on `**Done:**`'
MERGE_PHRASES=('ready to merge' 'merge it' 'merge PR')

section_collapsed() {  # <file> <heading> -> the section, collapsed to one line
  awk -v h="$2" '$0 == h { s = 1; next } s && /^## / { exit } s' "$1" | tr -s '\n ' ' '
}

reviewer_handoff_leaves_merge() {  # <report.md> <always-on-rules.md> <watch.md>
  local pair file heading text handoff p bad=0
  for pair in "$1|$CLOSING_HEADING" "$2|$NOTIFY_HEADING"; do
    file=${pair%%|*} heading=${pair#*|}
    text=$(section_collapsed "$file" "$heading")
    [ -n "$text" ] || { echo "no '$heading' section in $file"; bad=1; continue; }
    for p in "${MERGE_PHRASES[@]}"; do
      grep -qiwF -- "$p" <<<"$text" \
        && { echo "'$heading' in $file carries the merge phrase '$p'"; bad=1; }
    done
  done
  handoff=$(section_collapsed "$3" "$HANDOFF_HEADING")
  [ -n "$handoff" ] || { echo "no '$HANDOFF_HEADING' section in $3"; return 1; }
  [[ "$handoff" == *"$HANDOFF_DONE"* ]] \
    || { echo "'$HANDOFF_HEADING' in $3 no longer says $HANDOFF_DONE"; bad=1; }
  return "$bad"
}

@test "the closing-line contract carries no merge phrase, and the reviewer's handoff ends on Done" {
  run reviewer_handoff_leaves_merge "$CLOSING_FILE" "$RULES_FILE" "$HANDOFF_FILE"
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "a merge phrase in the closing-line or notify section, or the handoff's Done sentence removed, is caught" {
  local p report="$BATS_TEST_TMPDIR/report.md" rules="$BATS_TEST_TMPDIR/rules.md" \
    watch="$BATS_TEST_TMPDIR/watch.md"
  for p in "${MERGE_PHRASES[@]}"; do
    awk -v h="$CLOSING_HEADING" -v p="$p" '{ print } $0 == h { print "Notify `PR 570 approved — " p "`." }' \
      "$CLOSING_FILE" > "$report"
    run reviewer_handoff_leaves_merge "$report" "$RULES_FILE" "$HANDOFF_FILE"
    [ "$status" -ne 0 ] && [[ "$output" == *"'$CLOSING_HEADING' in $report carries the merge phrase '$p'"* ]] \
      || { echo "'$p' in the closing-line section was not caught: $output"; false; }
    awk -v h="$NOTIFY_HEADING" -v p="$p" '{ print } $0 == h { print "Notify `PR 570 approved — " p "`." }' \
      "$RULES_FILE" > "$rules"
    run reviewer_handoff_leaves_merge "$CLOSING_FILE" "$rules" "$HANDOFF_FILE"
    [ "$status" -ne 0 ] && [[ "$output" == *"'$NOTIFY_HEADING' in $rules carries the merge phrase '$p'"* ]] \
      || { echo "'$p' in the always-on notify section was not caught: $output"; false; }
  done
  # Removed from the collapsed section, so the sentence wrapped across lines goes too.
  printf '%s\n%s\n' "$HANDOFF_HEADING" "$(section_collapsed "$HANDOFF_FILE" "$HANDOFF_HEADING" \
    | sed 's/the handoff turn ends on `\*\*Done:\*\*`//')" > "$watch"
  run reviewer_handoff_leaves_merge "$CLOSING_FILE" "$RULES_FILE" "$watch"
  [ "$status" -ne 0 ] && [[ "$output" == *"no longer says"* ]] \
    || { echo "removing the Done sentence was not caught: $output"; false; }
}

# When to notify is the always-on rule's, so no skill file names the
# notification tool, and every file that prints or cites the closing line
# cites that rule or report.md's section by its quoted, path-qualified form.
# The bare words `closing line` don't count: the search finds files by them.
CLOSING_CITES=('"Notify when the operator owes an action"'
  'findings-review/references/report.md`, "The closing line"')

closing_line_sites_cite() {  # <skills-dir>
  local f text c cited bad=0
  while IFS= read -r f; do
    [ "$f" -ef "$CLOSING_FILE" ] && continue
    text=$(tr -s '\n ' ' ' < "$f")
    cited=0
    for c in "${CLOSING_CITES[@]}"; do
      [[ "$text" == *"$c"* ]] && cited=1
    done
    [ "$cited" -eq 1 ] || { echo "$f prints or cites the closing line without citing either section"; bad=1; }
  done < <(grep -rlE 'closing line|Your move' "$1")
  while IFS= read -r f; do
    echo "$f names PushNotification; when to notify is the always-on rule's"; bad=1
  done < <(grep -rlF PushNotification "$1")
  return "$bad"
}

@test "every closing-line site cites the notify rule or report.md's section, and no skill names PushNotification" {
  run closing_line_sites_cite "$ROOT/dnbg-workflow/skills"
  echo "$output"
  [ "$status" -eq 0 ]
}

@test "a closing-line site citing neither section, or a skill naming PushNotification, is caught" {
  local skills="$BATS_TEST_TMPDIR/skills"
  mkdir -p "$skills/x" "$skills/findings-review/references"
  cp "$CLOSING_FILE" "$skills/findings-review/references/report.md"
  CLOSING_FILE="$skills/findings-review/references/report.md"
  printf 'End on the closing line in `report.md`: **Your move:** merge.\n' > "$skills/x/bare.md"
  run closing_line_sites_cite "$skills"
  [ "$status" -ne 0 ] && [[ "$output" == *"x/bare.md prints or cites the closing line"* ]] \
    || { echo "a bare closing-line site was not caught: $output"; false; }
  printf 'End on the closing line in `<skill-dir>/../findings-review/references/report.md`, "The\nclosing line".\n' > "$skills/x/bare.md"
  run closing_line_sites_cite "$skills"
  [ "$status" -eq 0 ] || { echo "a wrapped quoted citation was not accepted: $output"; false; }
  printf 'Call `PushNotification` here.\n' > "$skills/x/notify.md"
  run closing_line_sites_cite "$skills"
  [ "$status" -ne 0 ] && [[ "$output" == *"x/notify.md names PushNotification"* ]] \
    || { echo "a skill naming PushNotification was not caught: $output"; false; }
}

# A `${user_config.<key>}` in a skill or an agent definition is filled only from
# the options its own plugin declares, and one naming a key the manifest lacks
# reaches the agent as the literal placeholder, which nothing reports.
user_config_placeholders() {  # <plugin-dir> -> file:line:placeholder
  local dir="${1%/}" sub
  for sub in skills agents; do
    [ -d "$dir/$sub" ] || continue
    grep -rnoE '\$\{user_config\.[^}]*\}' "$dir/$sub" || true
  done
}

undeclared_placeholders() {  # <plugin-dir>
  local dir="${1%/}" manifest hit key
  manifest="$dir/.claude-plugin/plugin.json"
  while IFS= read -r hit; do
    key=${hit##*\$\{user_config.}
    key=${key%\}}
    jq -e --arg k "$key" '.userConfig // {} | has($k)' "$manifest" > /dev/null \
      || echo "${hit%:*}: \${user_config.$key} names no userConfig key in $manifest"
  done < <(user_config_placeholders "$dir")
}

@test "every user_config placeholder in a skill or agent names a key its own plugin declares" {
  local dir seen="$BATS_TEST_TMPDIR/seen" undeclared="$BATS_TEST_TMPDIR/undeclared"
  for dir in "$ROOT"/dnbg-*/; do
    user_config_placeholders "$dir" >> "$seen"
    undeclared_placeholders "$dir" >> "$undeclared"
  done
  [ -s "$seen" ] || { echo "found no placeholders, so user_config_placeholders broke"; false; }
  cat "$undeclared"
  [ ! -s "$undeclared" ]
}

@test "a placeholder naming an undeclared key is caught, and one naming a declared key passes" {
  local plugin="$BATS_TEST_TMPDIR/plugin"
  mkdir -p "$plugin/.claude-plugin" "$plugin/skills/recap" "$plugin/agents"
  printf '%s\n' '{"userConfig": {"summary_dir": {"type": "string"}}}' > "$plugin/.claude-plugin/plugin.json"
  printf '%s\n' 'Write under `${user_config.summary_dir}`.' > "$plugin/skills/recap/SKILL.md"
  run undeclared_placeholders "$plugin"
  [ -z "$output" ] || { echo "a declared key was reported: $output"; false; }

  printf '%s\n' 'Search `${user_config.owners}`.' >> "$plugin/skills/recap/SKILL.md"
  run undeclared_placeholders "$plugin"
  [[ "$output" == *'SKILL.md:2: ${user_config.owners} names no userConfig key'* ]] \
    || { echo "an undeclared key was not caught: $output"; false; }
  [[ "$output" != *summary_dir* ]] || { echo "the declared key was reported with it: $output"; false; }

  printf '%s\n' 'Write under `${user_config.summary-dir}`.' > "$plugin/agents/writer.md"
  run undeclared_placeholders "$plugin"
  [[ "$output" == *'writer.md:1: ${user_config.summary-dir} names no'* ]] \
    || { echo "a misspelled key in an agent definition was not caught: $output"; false; }

  printf '%s\n' '{"name": "recap"}' > "$plugin/.claude-plugin/plugin.json"
  run undeclared_placeholders "$plugin"
  [[ "$output" == *'${user_config.summary_dir} names no'* && "$output" == *'${user_config.owners} names no'* ]] \
    || { echo "a manifest with no userConfig did not fail both placeholders: $output"; false; }
}

# The requirements page states the floors. It is not shipped with the plugins,
# so the setup check and each manifest's `engines` carry their own copies.
@test "the Claude Code floors in setup-check.sh and every manifest are the ones docs/requirements.md states" {
  local doc comforts script script_comforts p want got
  doc=$(sed -n 's/^\*\*Claude Code v\([0-9.]*[0-9]\) or newer\.\*\*.*/\1/p' "$ROOT/docs/requirements.md")
  comforts=$(sed -n 's/^`dnbg-comforts` needs \*\*v\([0-9.]*[0-9]\) or newer\*\*.*/\1/p' "$ROOT/docs/requirements.md")
  script=$(sed -n 's/^CLAUDE_CODE_FLOOR=//p' "$ROOT/dnbg-workflow/scripts/setup-check.sh")
  script_comforts=$(sed -n 's/^COMFORTS_FLOOR=//p' "$ROOT/dnbg-workflow/scripts/setup-check.sh")
  [ -n "$doc" ] || { echo "no floor parsed out of docs/requirements.md"; false; }
  [ -n "$comforts" ] || { echo "no dnbg-comforts floor parsed out of docs/requirements.md"; false; }
  [ "$doc" = "$script" ] || { echo "docs say $doc, setup-check.sh says $script"; false; }
  [ "$comforts" = "$script_comforts" ] || { echo "docs say $comforts for dnbg-comforts, setup-check.sh says $script_comforts"; false; }
  for p in "$ROOT"/dnbg-*/.claude-plugin/plugin.json; do
    want=">=$doc"
    # dnbg-all installs dnbg-comforts, so it needs that plugin's floor too.
    case "$(jq -r .name "$p")" in dnbg-comforts|dnbg-all) want=">=$comforts" ;; esac
    got=$(jq -r '.engines["claude-code"] // "none"' "$p")
    [ "$got" = "$want" ] || { echo "$p: engines says $got, docs say $want"; false; }
  done
}

@test "setup-check.sh looks for the tools docs/requirements.md lists" {
  local doc script
  doc=$(awk '/^\| Tool \|/{t=1; next} t && /^\| `/{print} t && !/^\|/{exit}' "$ROOT/docs/requirements.md" \
    | sed 's/^| `\([a-z0-9]*\)`.*/\1/' | sort | tr '\n' ' ')
  script=$(sed -n 's/^TOOLS="\(.*\)"$/\1/p' "$ROOT/dnbg-workflow/scripts/setup-check.sh" | tr ' ' '\n' | sort | tr '\n' ' ')
  [ -n "$doc" ] || { echo "no tools parsed out of docs/requirements.md"; false; }
  [ "$doc" = "$script" ] || { echo "docs list: $doc"; echo "setup-check.sh: $script"; false; }
}
