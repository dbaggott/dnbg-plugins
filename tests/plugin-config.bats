#!/usr/bin/env bats
#
# The mechanical options and the two gates, version stamp and retrospectives,
# at the level where they resolve: scripts/options.sh, as lib.sh sources it.
# Each option is set through its DNBG_WORKFLOW_<KEY>; tests/options.bats covers the
# file. HOME is the test's own, so the operator's options cannot answer.

LIB="${BATS_TEST_DIRNAME}/../dnbg-workflow/hooks/lib.sh"

setup() {
  export HOME="$BATS_TEST_TMPDIR"
  unset XDG_CONFIG_HOME XDG_DATA_HOME CLAUDE_CONFIG_DIR
  while IFS= read -r v; do unset "$v"; done < <(compgen -e | grep '^DNBG_' || true)
  # shellcheck source=../dnbg-workflow/hooks/lib.sh
  . "$LIB"
}

# Each resolve runs in a subshell with the option set, so a configured value can
# never leak into the next assertion. A bare `VAR=x option ...` prefix would be
# shorter and is not portable for a *function* call — POSIX has the assignment
# persist afterwards, and bash follows that in POSIX mode — which is precisely
# the leak this avoids.
with_worktree_path() {  # <value>
  ( export DNBG_WORKFLOW_WORKTREE_PATH="$1"; option worktree_path )
}

with_claim_label() {  # <value>
  ( export DNBG_WORKFLOW_CLAIM_LABEL="$1"; option claim_label )
}

with_retrospective_dir() {  # <value>
  ( export DNBG_WORKFLOW_RETROSPECTIVE_DIR="$1"; option retrospective_dir )
}

with_findings_dir() {  # <value>
  ( export DNBG_WORKFLOW_FINDINGS_DIR="$1"; option findings_dir )
}

with_data_dir() {  # <value> <key>
  ( export DNBG_WORKFLOW_DATA_DIR="$1"; option "$2" )
}

# Same subshell discipline, but the answer is an exit status rather than output,
# so this prints one of two words for a `[ ... = ... ]` to compare. A bare
# `with_version_stamp x` under `[ ... ]` would test the *string*, which is
# non-empty either way and passes on both.
with_version_stamp() {  # <value>
  ( export DNBG_WORKFLOW_VERSION_STAMP="$1"
    if option_on version_stamp; then echo on; else echo off; fi )
}

with_retrospectives() {  # <value>
  ( export DNBG_WORKFLOW_RETROSPECTIVES="$1"
    if option_on retrospectives; then echo on; else echo off; fi )
}

# --- defaults ----------------------------------------------------------------

@test "an unconfigured session resolves every knob to the documented defaults" {
  # The whole zero-config contract in one test: behavior identical to the plugin
  # before the knobs existed.
  [ "$(option worktree_path)" = ".worktrees" ]
  [ "$(option claim_label)" = "assigned:agent-session" ]
  [ "$(option retrospective_dir)" = "~/.local/share/dnbg-plugins/retrospectives" ]
  [ "$(option findings_dir)" = "~/.local/share/dnbg-plugins/findings" ]
}

@test "an empty value is the same as unset" {
  # An import copies no empty value, but a hand-edited file or a DNBG_WORKFLOW_<KEY> set
  # empty reaches this state.
  [ "$(with_worktree_path '')" = ".worktrees" ]
  [ "$(with_claim_label '')" = "assigned:agent-session" ]
  [ "$(with_retrospective_dir '')" = "~/.local/share/dnbg-plugins/retrospectives" ]
  [ "$(with_findings_dir '')" = "~/.local/share/dnbg-plugins/findings" ]
}

@test "the claim label default is the one issue-workflow claims with" {
  # Pinned by value, not by comparison against the skill: making the name a knob
  # must not quietly revert the default to the vendor-named label it replaced.
  [ "$(option_default claim_label)" = "assigned:agent-session" ]
  [ "$(option_default claim_label)" != "assigned:claude-code" ]
}

# --- worktree path -----------------------------------------------------------

@test "a configured repo-relative worktree path is used" {
  [ "$(with_worktree_path 'wt')" = "wt" ]
  [ "$(with_worktree_path 'build/wt')" = "build/wt" ]
}

@test "trailing slashes are stripped so callers can join with one slash" {
  # `.worktrees` and `.worktrees/` are one configuration, not two. Without this
  # the block message renders `wt//<branch-name>`.
  [ "$(with_worktree_path 'wt/')" = "wt" ]
  [ "$(with_worktree_path 'wt///')" = "wt" ]
}

@test "an absolute worktree path is rejected and falls back to the default" {
  [ -n "$(worktree_path_rejection '/tmp/wt')" ]
  [ "$(with_worktree_path '/tmp/wt')" = ".worktrees" ]
}

@test "a home-relative worktree path is rejected" {
  # `~/wt` is absolute in the only sense that matters here, and git would take it
  # literally — creating a directory actually named `~` inside the repo.
  [ -n "$(worktree_path_rejection '~/wt')" ]
  [ -n "$(worktree_path_rejection '~')" ]
  [ "$(with_worktree_path '~/wt')" = ".worktrees" ]
}

@test "a worktree path with a .. segment is rejected wherever the segment sits" {
  # Relative-looking and still outside the repo. Each position is its own pattern
  # in the case, so each one is checked.
  [ -n "$(worktree_path_rejection '..')" ]
  [ -n "$(worktree_path_rejection '../wt')" ]
  [ -n "$(worktree_path_rejection 'build/..')" ]
  [ -n "$(worktree_path_rejection 'build/../../wt')" ]
  [ "$(with_worktree_path '../wt')" = ".worktrees" ]
}

@test "a path merely containing dots is not mistaken for a .. escape" {
  # The rejection is on the `..` path *segment*. A directory whose name happens to
  # contain dots is ordinary, and rejecting it would be a false positive with no
  # workaround available to the operator.
  [ -z "$(worktree_path_rejection '.worktrees')" ]
  [ -z "$(worktree_path_rejection 'a..b')" ]
  [ -z "$(worktree_path_rejection 'wt/a..b')" ]
  [ "$(with_worktree_path 'a..b')" = "a..b" ]
}

@test "a worktree path that would render an unrunnable command is rejected" {
  # The value is interpolated into the block message and the session-start note,
  # both of which an agent retypes as a shell command. `my wt` splits into two
  # arguments, so git reads `wt/<branch-name>` as a commit-ish and creates
  # nothing; `-x` is read as an option. Same failure shape as an escaping path —
  # a configured value producing an instruction that cannot work.
  [ -n "$(worktree_path_rejection 'my wt')" ]
  [ -n "$(worktree_path_rejection '-x')" ]
  [ "$(with_worktree_path 'my wt')" = ".worktrees" ]
  [ "$(with_worktree_path '-x')" = ".worktrees" ]
}

@test "a worktree path carrying shell metacharacters is rejected" {
  # Worse than unrunnable: the block message is read as an instruction, so a `;`
  # or a `$(` turns it into a *different* command rather than a broken one.
  [ -n "$(worktree_path_rejection ';rm -rf x')" ]
  [ -n "$(worktree_path_rejection 'wt$(id)')" ]
  [ -n "$(worktree_path_rejection 'wt*')" ]
  [ -n "$(worktree_path_rejection "$(printf 'a\nb')")" ]
  [ "$(with_worktree_path ';rm -rf x')" = ".worktrees" ]
}

@test "the character rule does not reject the paths people actually use" {
  # The rule has to stay a guard rather than becoming a second source of false
  # rejections — the default itself has to pass it.
  [ -z "$(worktree_path_rejection '.worktrees')" ]
  [ -z "$(worktree_path_rejection 'wt')" ]
  [ -z "$(worktree_path_rejection 'build/wt')" ]
  [ -z "$(worktree_path_rejection '.git/wt')" ]
  [ -z "$(worktree_path_rejection 'my-wt_2')" ]
}

@test "a path of only slashes falls back rather than resolving to the repo root" {
  # Stripping runs before the emptiness test for exactly this: `/` strips to
  # nothing, and an empty root would silently mean the repo itself — every
  # worktree created over the main checkout.
  [ "$(with_worktree_path '/')" = ".worktrees" ]
  [ "$(with_worktree_path '///')" = ".worktrees" ]
}

# --- claim label -------------------------------------------------------------

@test "a configured claim label inside the namespace is used" {
  [ -z "$(claim_label_rejection 'assigned:my-bot')" ]
  [ "$(with_claim_label 'assigned:my-bot')" = "assigned:my-bot" ]
}

@test "a claim label outside the assigned: namespace is rejected" {
  # The failure this prevents is silent in both directions — this plugin's claims
  # stop being visible to other claimants, and theirs stop being visible here.
  [ -n "$(claim_label_rejection 'in-progress')" ]
  [ -n "$(claim_label_rejection 'claimed:agent')" ]
  [ "$(with_claim_label 'in-progress')" = "assigned:agent-session" ]
}

@test "the bare namespace is rejected, not accepted as a prefix match" {
  # `assigned:` passes a naive prefix test while naming no claimant at all, which
  # is why the case checks it before the prefix pattern rather than after.
  [ -n "$(claim_label_rejection 'assigned:')" ]
  [ "$(with_claim_label 'assigned:')" = "assigned:agent-session" ]
}

@test "a label that merely contains the namespace is rejected" {
  # The requirement is a prefix. `not-assigned:x` contains the string and is a
  # different namespace entirely.
  [ -n "$(claim_label_rejection 'not-assigned:x')" ]
  [ "$(with_claim_label 'not-assigned:x')" = "assigned:agent-session" ]
}

@test "rejection reasons name what is wrong, not just that something is" {
  # These strings are rendered into the session-start note verbatim, and a note
  # saying a value was ignored without saying why leaves the operator guessing at
  # the fix.
  [[ "$(worktree_path_rejection '/tmp/wt')" == *"absolute"* ]]
  [[ "$(worktree_path_rejection '../wt')" == *".."* ]]
  [[ "$(claim_label_rejection 'in-progress')" == *"assigned:"* ]]
}

# --- retrospective directory -------------------------------------------------

@test "a configured absolute or home-relative retrospective directory is used" {
  [ "$(with_retrospective_dir '/var/retros')" = "/var/retros" ]
  [ "$(with_retrospective_dir '~/notes/retros')" = "~/notes/retros" ]
  [ "$(with_retrospective_dir '~/notes/retros/')" = "~/notes/retros" ]
}

@test "a retrospective directory that names no place of its own is rejected" {
  # It lives outside every repo, so a relative path would land in whichever
  # checkout the writing agent happens to stand in.
  [ -n "$(outside_repo_dir_rejection 'retros')" ]
  [ -n "$(outside_repo_dir_rejection './retros')" ]
  [ -n "$(outside_repo_dir_rejection '~')" ]
  [ -n "$(outside_repo_dir_rejection '~other/retros')" ]
  [ "$(with_retrospective_dir 'retros')" = "~/.local/share/dnbg-plugins/retrospectives" ]
  [ "$(with_retrospective_dir '/')" = "~/.local/share/dnbg-plugins/retrospectives" ]
  [ "$(with_retrospective_dir '~/')" = "~/.local/share/dnbg-plugins/retrospectives" ]
  # Rejected as resolved, so the session-start note reports it instead of the
  # value falling back unannounced.
  [ -n "$(outside_repo_dir_rejection '~//')" ]
  [ -n "$(outside_repo_dir_rejection '//')" ]
}

@test "a retrospective directory that would render an unrunnable command is rejected" {
  [ -n "$(outside_repo_dir_rejection '/my retros')" ]
  [ -n "$(outside_repo_dir_rejection '~/r;rm -rf x')" ]
  [ -n "$(outside_repo_dir_rejection '/r$(id)')" ]
  [ -n "$(outside_repo_dir_rejection '/a/~b')" ]
  [ "$(with_retrospective_dir '/my retros')" = "~/.local/share/dnbg-plugins/retrospectives" ]
}

@test "the retrospective default passes its own rule" {
  [ -z "$(outside_repo_dir_rejection "$(option retrospective_dir)")" ]
}

# --- findings directory ------------------------------------------------------
#
# It shares the retrospective directory's rule, so the rejection cases above
# cover it; these pin that its resolver applies that rule to its own variable and
# falls back to its own default.

@test "a configured absolute or home-relative findings directory is used" {
  [ "$(with_findings_dir '/var/findings')" = "/var/findings" ]
  [ "$(with_findings_dir '~/notes/findings')" = "~/notes/findings" ]
  [ "$(with_findings_dir '~/notes/findings/')" = "~/notes/findings" ]
}

@test "a rejected findings directory falls back to the findings default" {
  [ "$(with_findings_dir 'findings')" = "~/.local/share/dnbg-plugins/findings" ]
  [ "$(with_findings_dir '~/')" = "~/.local/share/dnbg-plugins/findings" ]
  [ "$(with_findings_dir '/my findings')" = "~/.local/share/dnbg-plugins/findings" ]
}

@test "the findings default passes its own rule" {
  [ -z "$(outside_repo_dir_rejection "$(option findings_dir)")" ]
}

# --- data directory ----------------------------------------------------------

@test "a configured data directory moves both directories under it" {
  [ "$(with_data_dir '/var/dnbg' data_dir)" = "/var/dnbg" ]
  [ "$(with_data_dir '~/dnbg/' retrospective_dir)" = "~/dnbg/retrospectives" ]
  [ "$(with_data_dir '~/dnbg' findings_dir)" = "~/dnbg/findings" ]
}

@test "a directory set on its own wins over the data directory" {
  [ "$( export DNBG_WORKFLOW_RETROSPECTIVE_DIR='~/retros'
        with_data_dir '~/dnbg' retrospective_dir )" = "~/retros" ]
  [ "$( export DNBG_WORKFLOW_FINDINGS_DIR='~/findings'
        with_data_dir '~/dnbg' findings_dir )" = "~/findings" ]
}

@test "a rejected directory falls back under the configured data directory" {
  [ "$( export DNBG_WORKFLOW_RETROSPECTIVE_DIR='retros'
        with_data_dir '~/dnbg' retrospective_dir )" = "~/dnbg/retrospectives" ]
}

@test "a rejected data directory falls back to the data default" {
  [ "$(with_data_dir 'dnbg' data_dir)" = "~/.local/share/dnbg-plugins" ]
  [ "$(with_data_dir '/my dnbg' retrospective_dir)" = "~/.local/share/dnbg-plugins/retrospectives" ]
}

@test "the data default passes its own rule" {
  [ -z "$(outside_repo_dir_rejection "$(default_data_dir)")" ]
}

# --- the version stamp -------------------------------------------------------
#
# A gate, not a value, and the only knob here whose wrong answer is visible to
# other people: it appends a marker to PR descriptions, review bodies and issue
# comments. So it reads the affirmative and everything else means off — the
# opposite shape to the two knobs above, which take a configured value and fall
# back only on a rejection.

@test "an unconfigured session does not stamp" {
  ! option_on version_stamp
}

@test "the affirmative turns it on in any casing" {
  # `true` is the only value that does: a JSON boolean reads as it, and so did
  # every value the import copies. Casing is what no visible failure pins, so it
  # is what the glob absorbs.
  [ "$(with_version_stamp true)" = on ]
  [ "$(with_version_stamp TRUE)" = on ]
  [ "$(with_version_stamp True)" = on ]
}

@test "everything else is off, including values that look like a yes" {
  # `false` is the off a file holds. The rest are the shapes a
  # hand-written or typo'd value takes — and none may be read as consent,
  # because the stamp publishes under the operator's name.
  [ "$(with_version_stamp false)" = off ]
  [ "$(with_version_stamp FALSE)" = off ]
  [ "$(with_version_stamp 0)" = off ]
  [ "$(with_version_stamp 1)" = off ]
  [ "$(with_version_stamp '')" = off ]
  [ "$(with_version_stamp yes)" = off ]
  [ "$(with_version_stamp on)" = off ]
  [ "$(with_version_stamp 'true ')" = off ]
}

# --- retrospectives ----------------------------------------------------------
#
# The stamp's gate shape: on, every close-out writes a file under the operator's
# home directory, so a value this cannot read leaves it off.

@test "an unconfigured session writes no retrospectives" {
  ! option_on retrospectives
}

@test "the affirmative turns retrospectives on in any casing" {
  [ "$(with_retrospectives true)" = on ]
  [ "$(with_retrospectives TRUE)" = on ]
  [ "$(with_retrospectives True)" = on ]
}

@test "every other retrospectives value is off" {
  [ "$(with_retrospectives false)" = off ]
  [ "$(with_retrospectives '')" = off ]
  [ "$(with_retrospectives 1)" = off ]
  [ "$(with_retrospectives on)" = off ]
  [ "$(with_retrospectives yes)" = off ]
}
