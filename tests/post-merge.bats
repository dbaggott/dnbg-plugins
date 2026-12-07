#!/usr/bin/env bats
#
# Tests for the post-merge cleanup. Each runs against a real checkout whose
# `origin` is a bare repository at `<tmp>/acme/r.git`, so it reads as acme/r.
# `gh` is stubbed: the PR and the repo settings come from files the test
# writes, `--jq` is applied to them with the real jq, and the remote branch
# deletion is recorded rather than sent. No role is configured, so the author
# falls back to the operator.

bats_require_minimum_version 1.5.0

POST_MERGE="${BATS_TEST_DIRNAME}/../dnbg-workflow/scripts/post-merge.sh"

setup() {
  local v
  for v in $(compgen -v DNBG_); do unset "$v"; done
  unset GH_TOKEN GITHUB_TOKEN
  export XDG_CONFIG_HOME="$BATS_TEST_TMPDIR/xdg"; mkdir -p "$XDG_CONFIG_HOME"
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com

  STUB="$BATS_TEST_TMPDIR/bin"; mkdir -p "$STUB"
  export CALLS="$BATS_TEST_TMPDIR/calls"; : > "$CALLS"
  export PR_JSON="$BATS_TEST_TMPDIR/pr.json" REPO_JSON="$BATS_TEST_TMPDIR/repo.json"
  export REFS_JSON="$BATS_TEST_TMPDIR/refs.json" DELETE_FAIL="$BATS_TEST_TMPDIR/delete-fail"
  echo '[]' > "$REFS_JSON"
  export GQL="$BATS_TEST_TMPDIR/gql"; mkdir -p "$GQL"
  links '<p>No issue.</p>'
  cat > "$STUB/gh" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$CALLS"
jq_of() {  # <json file> <args…> — applies any --jq in the args
  local prev="" expr="."
  for a in "$@"; do [ "$prev" != --jq ] || expr=$a; prev=$a; done
  jq -r "$expr" "$1"
}
# GitHub matches a repo's name without case.
case "$(printf '%s %s' "$1" "$2" | tr '[:upper:]' '[:lower:]')" in
  "pr view")  # the head commit is the origin's, as GitHub's is
    jq --arg o "$(git -C "$BARE_ORIGIN" rev-parse --verify -q refs/heads/feature)" '.headRefOid = $o' "$PR_JSON" ;;
  "api user") echo operator-login ;;
  "api graphql")  # answered from $GQL, where a missing file is a failed read
    for a in "$@"; do case "$a" in owner=*) o=${a#*=} ;; repo=*) r=${a#*=} ;; n=*) n=${a#*=} ;; esac; done
    case "$*" in
      *closingIssuesReferences*) cat "$GQL/links" ;;
      *issueOrPullRequest*) cat "$GQL/$o.$r.$n" ;;
      *blocking*) cat "$GQL/$o.$r.$n.blocking" ;;
    esac ;;
  "api -x") [ ! -e "$DELETE_FAIL" ] ;;
  "api repos/acme/r") shift 2; jq_of "$REPO_JSON" "$@" ;;
  "api repos/acme/r/git/matching-refs/"*) shift 2; jq_of "$REFS_JSON" "$@" ;;
  *) exit 1 ;;
esac
EOF
  chmod +x "$STUB/gh"
  export PATH="$STUB:$PATH"

  # Resolved, since git reports a worktree's path with symlinks resolved.
  TMP=$(cd "$BATS_TEST_TMPDIR" && pwd -P)
  ORIGIN="$TMP/acme/r.git"; export BARE_ORIGIN="$ORIGIN"
  CHECKOUT="$TMP/checkout"
  git init -q --bare -b main "$ORIGIN"
  git init -q -b main "$CHECKOUT"
  git -C "$CHECKOUT" remote add origin "$ORIGIN"
  git -C "$CHECKOUT" commit -q --allow-empty -m base
  git -C "$CHECKOUT" push -q -u origin main
}

pr() {  # <state> [auto-merge: scheduled|none] [cross-repository: true|false]
  jq -n --arg s "$1" --arg a "${2:-none}" --argjson x "${3:-false}" \
    '{state: $s, headRefName: "feature", isCrossRepository: $x,
      autoMergeRequest: (if $a == "scheduled" then {mergeMethod: "SQUASH"} else null end)}' > "$PR_JSON"
}

settings() {  # <allow_squash_merge> <delete_branch_on_merge> [allow_rebase_merge]
  jq -n --argjson s "$1" --argjson d "$2" --argjson r "${3:-false}" \
    '{default_branch: "main", allow_squash_merge: $s, allow_rebase_merge: $r, delete_branch_on_merge: $d}' > "$REPO_JSON"
}

# The feature branch, checked out in a worktree at <path>, one commit ahead of
# main; with `merged`, main is fast-forwarded onto it on the origin, as a merge
# commit leaves the branch an ancestor of the base, and without it the branch
# is left unmerged locally, as a squash leaves it.
feature() {  # <worktree path> [merged]
  git -C "$CHECKOUT" worktree add -q "$1" -b feature main
  git -C "$1" commit -q --allow-empty -m work
  git -C "$1" push -q origin feature
  git -C "$1" push -q origin "feature:refs/pull/7/head"
  if [ "${2:-}" = merged ]; then
    git -C "$1" push -q origin feature:main
  else
    git -C "$CHECKOUT" commit -q --allow-empty -m squashed
    git -C "$CHECKOUT" push -q origin main
    git -C "$CHECKOUT" reset -q --hard HEAD~1
  fi
}

# What the PR links: its rendered description, then one issue object per issue
# it links with a closing keyword.
links() {  # <description HTML> [issue JSON…]
  local html=$1; shift
  printf '%s\n' "$@" | jq -s --arg h "$html" '{data: {repository: {pullRequest: {bodyHTML: $h,
    closingIssuesReferences: {totalCount: length, nodes: .}}}}}' > "$GQL/links"
}

url() { echo "https://github.com/${1%#*}/issues/${1#*#}"; }  # <owner/repo#n>

# An issue's JSON, also stored as the answer to a read of it. It blocks nothing
# until `blocks` says otherwise.
issue() {  # <owner/repo#n> <OPEN|CLOSED> [parent owner/repo#n]
  local key=${1//[\/#]/.} json
  json=$(jq -nc --arg u "$(url "$1")" --arg s "$2" --arg p "${3:+$(url "$3")}" \
    '{url: $u, state: $s, parent: (if $p == "" then null else {url: $p} end)}')
  jq -n --argjson i "$json" '{data: {repository: {issueOrPullRequest: ({__typename: "Issue"} + $i)}}}' > "$GQL/$key"
  [ -e "$GQL/$key.blocking" ] || blocks "$1"
  echo "$json"
}

blocks() {  # <owner/repo#n> [blocked issue JSON…]
  local key=${1//[\/#]/.}; shift
  printf '%s\n' "$@" | jq -s '{data: {repository: {issue: {blocking: {totalCount: length, nodes: .}}}}}' > "$GQL/$key.blocking"
}

sweep_lines() { grep -E '^(sweep=|step=sweep )' <<< "$output"; }

run_cleanup() {
  run --separate-stderr bash -c 'cd "$1" && "$2" acme/r 7' _ "$CHECKOUT" "$POST_MERGE"
}

@test "a squash-merging repo deletes the unmerged local branch with -D" {
  pr MERGED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  run_cleanup
  [ "$output" = "$(printf '%s\n' \
    "step=worktree result=removed path=$CHECKOUT/.worktrees/feature" \
    "step=switch result=ok branch=main" "step=pull result=ok" \
    "step=branch result=deleted flag=-D" "step=remote result=by-repo" \
    "step=sweep result=ok count=0" \
    "result=OK pr=7 branch=feature")" ]
  [ ! -e "$CHECKOUT/.worktrees/feature" ]
  ! git -C "$CHECKOUT" show-ref --verify --quiet refs/heads/feature || false
  [ "$(git -C "$CHECKOUT" rev-parse main)" = "$(git -C "$ORIGIN" rev-parse main)" ]
}

@test "a repo that does not squash deletes the merged branch with -d" {
  pr MERGED; settings false true
  feature "$CHECKOUT/.worktrees/feature" merged
  run_cleanup
  [[ $output == *"step=branch result=deleted flag=-d"* ]]
  [[ ${lines[-1]} == "result=OK pr=7 branch=feature" ]]
}

@test "a rebase-merging repo deletes with -D too" {
  pr MERGED; settings false true true
  feature "$CHECKOUT/.worktrees/feature"
  run_cleanup
  [[ $output == *"step=branch result=deleted flag=-D"* ]]
  [ "${lines[-1]}" = "result=OK pr=7 branch=feature" ]
}

@test "a local branch ahead of the PR's head is kept, and the result names the branch" {
  pr MERGED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  git -C "$CHECKOUT/.worktrees/feature" commit -q --allow-empty -m unpushed
  run_cleanup
  [[ $output == *"step=branch result=failed flag=-D"* ]]
  [ "${lines[-1]}" = "result=FAILED failed=branch pr=7 branch=feature" ]
  git -C "$CHECKOUT" show-ref --verify --quiet refs/heads/feature
  [[ $stderr == *"holds commits the PR's head"* ]]
}

# GitHub's "Update branch", or someone else's push, moves the PR's head past
# the local tip, and a squash merge leaves that head unfetched.
@test "a local branch behind the PR's head is deleted, the head fetched first" {
  pr MERGED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  local clone="$TMP/other"
  git clone -q -b feature "$ORIGIN" "$clone"
  git -C "$clone" commit -q --allow-empty -m update-branch
  git -C "$clone" push -q origin feature "feature:refs/pull/7/head"
  ! git -C "$CHECKOUT" cat-file -e "$(git -C "$ORIGIN" rev-parse feature)^{commit}" 2>/dev/null || false
  run_cleanup
  [[ $output == *"step=branch result=deleted flag=-D"* ]]
  [ "${lines[-1]}" = "result=OK pr=7 branch=feature" ]
}

@test "a PR from a fork leaves the base repo's same-named branch alone" {
  pr MERGED none true; settings true false
  feature "$CHECKOUT/.worktrees/feature"
  run_cleanup
  [[ $output == *"step=remote result=fork"* ]]
  ! grep -q -- '-X DELETE' "$CALLS" || false
}

@test "the repo is matched without case" {
  pr MERGED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  run --separate-stderr bash -c 'cd "$1" && "$2" ACME/R 7' _ "$CHECKOUT" "$POST_MERGE"
  [ "${lines[-1]}" = "result=OK pr=7 branch=feature" ]
}

@test "a worktree outside .worktrees/ is found and removed" {
  pr MERGED; settings true true
  feature "$TMP/elsewhere/wt"
  run_cleanup
  [ "${lines[0]}" = "step=worktree result=removed path=$TMP/elsewhere/wt" ]
  [ ! -e "$TMP/elsewhere/wt" ]
  [ "${lines[-1]}" = "result=OK pr=7 branch=feature" ]
}

@test "delete_branch_on_merge off deletes the remote branch as the author" {
  pr MERGED; settings true false
  feature "$CHECKOUT/.worktrees/feature"
  run_cleanup
  [[ $output == *"step=remote result=deleted"* ]]
  grep -qx 'api -X DELETE repos/acme/r/git/refs/heads/feature' "$CALLS"
  ! git -C "$CHECKOUT" show-ref --verify --quiet refs/remotes/origin/feature || false
  [ "${lines[-1]}" = "result=OK pr=7 branch=feature" ]
}

@test "delete_branch_on_merge on makes no delete call" {
  pr MERGED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  run_cleanup
  [[ $output == *"step=remote result=by-repo"* ]]
  ! grep -q -- '-X DELETE' "$CALLS" || false
}

@test "a remote branch already gone counts as done, and one still there as failed" {
  pr MERGED; settings true false
  feature "$CHECKOUT/.worktrees/feature"
  touch "$DELETE_FAIL"
  run_cleanup
  [[ $output == *"step=remote result=absent"* ]]
  [ "${lines[-1]}" = "result=OK pr=7 branch=feature" ]

  git -C "$CHECKOUT" branch -q feature "$(git -C "$ORIGIN" rev-parse feature)"
  echo '[{"ref": "refs/heads/feature"}]' > "$REFS_JSON"
  run_cleanup
  [[ $output == *"step=remote result=failed"* ]]
  [ "${lines[-1]}" = "result=FAILED failed=remote pr=7 branch=feature" ]
}

@test "a worktree already gone counts as done, and is pruned" {
  pr MERGED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  rm -rf "$CHECKOUT/.worktrees/feature"
  run_cleanup
  [ "${lines[0]}" = "step=worktree result=absent path=$CHECKOUT/.worktrees/feature" ]
  [[ $output == *"step=branch result=deleted flag=-D"* ]]
  [ "${lines[-1]}" = "result=OK pr=7 branch=feature" ]
  ! git -C "$CHECKOUT" worktree list --porcelain | grep -q feature || false
}

@test "a failed pull still deletes the branch, and the result line names the pull" {
  pr MERGED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  # Local main diverges from the origin's, so the fast-forward is refused.
  git -C "$CHECKOUT" commit -q --allow-empty -m local-only
  run_cleanup
  [[ $output == *"step=pull result=failed"* ]]
  [[ $output == *"step=branch result=deleted flag=-D"* ]]
  [ "${lines[-1]}" = "result=FAILED failed=pull pr=7 branch=feature" ]
}

@test "an open PR removes nothing and says whether auto-merge is scheduled" {
  pr OPEN scheduled; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  run_cleanup
  [ "$output" = "result=NOT-MERGED state=OPEN auto_merge=scheduled" ]
  [ -d "$CHECKOUT/.worktrees/feature" ]
  git -C "$CHECKOUT" show-ref --verify --quiet refs/heads/feature
  ! grep -q '^api repos' "$CALLS" || false
}

@test "a PR closed unmerged removes nothing" {
  pr CLOSED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  run_cleanup
  [ "$output" = "result=NOT-MERGED state=CLOSED auto_merge=none" ]
  [ -d "$CHECKOUT/.worktrees/feature" ]
}

@test "run from inside the worktree, the steps still run in the main checkout" {
  pr MERGED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  run --separate-stderr bash -c 'cd "$1" && "$2" acme/r 7' _ "$CHECKOUT/.worktrees/feature" "$POST_MERGE"
  [ "${lines[-1]}" = "result=OK pr=7 branch=feature" ]
  [ "$(git -C "$CHECKOUT" branch --show-current)" = main ]
}

@test "a checkout of another repo is refused before anything runs" {
  pr MERGED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  run --separate-stderr bash -c 'cd "$1" && "$2" acme/other 7' _ "$CHECKOUT" "$POST_MERGE"
  [ "$output" = "result=ERROR reason=wrong-repo" ]
  [ -d "$CHECKOUT/.worktrees/feature" ]
  [ ! -s "$CALLS" ]
}

# --- the issue sweep -----------------------------------------------------------

# No worktree or branch is left to clean up, which every step takes as done.
run_sweep() {
  pr MERGED; settings true true
  git -C "$CHECKOUT" push -q origin main:feature
  run_cleanup
}

@test "each source lists its open issues, and a closed issue is left out" {
  local own still
  own=$(issue acme/r#1 CLOSED); still=$(issue acme/r#2 OPEN)
  blocks acme/r#1 "$(issue acme/r#3 OPEN)" "$(issue acme/r#4 CLOSED)"
  issue acme/r#5 OPEN; issue acme/r#6 CLOSED
  links "<a href=\"$(url acme/r#5)#issuecomment-9\">c</a> $(url acme/r#6)" "$own" "$still"
  run_sweep
  [ "$(sweep_lines)" = "$(printf '%s\n' \
    "sweep=$(url acme/r#2) via=closes sibling=0" \
    "sweep=$(url acme/r#5) via=description sibling=0" \
    "sweep=$(url acme/r#3) via=blocked-by sibling=0" \
    "step=sweep result=ok count=3")" ]
  [ "${lines[-1]}" = "result=OK pr=7 branch=feature" ]
}

@test "an issue under a closing-linked issue's parent is a sibling, and one under another is not" {
  local own; own=$(issue acme/r#1 CLOSED acme/r#100)
  blocks acme/r#1 "$(issue acme/r#3 OPEN acme/r#100)" "$(issue acme/r#4 OPEN acme/r#200)"
  links "$(url acme/r#100)" "$own"; issue acme/r#100 OPEN
  run_sweep
  [ "$(sweep_lines)" = "$(printf '%s\n' \
    "sweep=$(url acme/r#100) via=description sibling=0" \
    "sweep=$(url acme/r#3) via=blocked-by sibling=1" \
    "sweep=$(url acme/r#4) via=blocked-by sibling=0" \
    "step=sweep result=ok count=3")" ]
}

@test "with no closing-linked issue, whether an issue is a sibling is unknown" {
  issue acme/r#5 OPEN acme/r#100
  links "$(url acme/r#5)"
  run_sweep
  [ "$(sweep_lines)" = "$(printf '%s\n' \
    "sweep=$(url acme/r#5) via=description sibling=unknown" \
    "step=sweep result=ok count=1")" ]
}

@test "a linked issue GitHub has not closed yet is listed as the PR's own, and so is what it blocks" {
  local own; own=$(issue acme/r#1 OPEN acme/r#100)
  blocks acme/r#1 "$(issue acme/r#3 OPEN)"
  links "" "$own"
  run_sweep
  [ "$(sweep_lines)" = "$(printf '%s\n' \
    "sweep=$(url acme/r#1) via=closes sibling=0" \
    "sweep=$(url acme/r#3) via=blocked-by sibling=0" \
    "step=sweep result=ok count=2")" ]
}

@test "an issue several sources have is printed once, whatever its URL's case" {
  local one two; one=$(issue acme/r#1 OPEN); two=$(issue acme/r#2 OPEN)
  blocks acme/r#1 "$two" "$(issue acme/r#3 OPEN)"
  links "$(url ACME/r#1) $(url acme/r#3) $(url acme/r#3)" "$one" "$two"
  run_sweep
  [ "$(sweep_lines)" = "$(printf '%s\n' \
    "sweep=$(url acme/r#1) via=closes sibling=0" \
    "sweep=$(url acme/r#2) via=closes sibling=0" \
    "sweep=$(url acme/r#3) via=description sibling=0" \
    "step=sweep result=ok count=3")" ]
}

@test "an issue named by its repo's old name is printed once, under its current URL" {
  local own; own=$(issue acme/r#1 OPEN)
  links "$(url acme/old#1) $(url acme/old#2) $(url acme/r#2)" "$own"
  issue acme/r#2 OPEN
  cp "$GQL/acme.r.1" "$GQL/acme.old.1"; cp "$GQL/acme.r.2" "$GQL/acme.old.2"
  run_sweep
  [ "$(sweep_lines)" = "$(printf '%s\n' \
    "sweep=$(url acme/r#1) via=closes sibling=0" \
    "sweep=$(url acme/r#2) via=description sibling=0" \
    "step=sweep result=ok count=2")" ]
}

@test "what a linked issue in another repo blocks is read in that repo" {
  local own; own=$(issue other/x#1 CLOSED)
  issue acme/r#1 CLOSED
  blocks other/x#1 "$(issue other/x#3 OPEN)"
  links "" "$own"
  run_sweep
  [ "$(sweep_lines)" = "$(printf '%s\n' \
    "sweep=$(url other/x#3) via=blocked-by sibling=0" \
    "step=sweep result=ok count=1")" ]
}

# GitHub renders a link to a PR with an `/issues/<n>` URL beside the `/pull/<n>`
# one, so a PR is told by the read.
@test "a PR in the description is skipped, and the rendered description is what is read" {
  echo '{"data": {"repository": {"issueOrPullRequest": {"__typename": "PullRequest"}}}}' > "$GQL/acme.r.8"
  links "<a data-url=\"$(url acme/r#8)\" href=\"https://github.com/acme/r/pull/8\">#8</a>"
  run_sweep
  [ "$(sweep_lines)" = "step=sweep result=ok count=0" ]
  grep -q bodyHTML "$CALLS"
}

@test "a description URL that resolves to no issue is skipped" {
  echo '{"data": {"repository": null}, "errors": [{"type": "NOT_FOUND"}]}' > "$GQL/acme.api.23"
  links "<code>$(url acme/api#23)</code>"
  run_sweep
  [ "$(sweep_lines)" = "step=sweep result=ok count=0" ]
}

@test "a failed read leaves the cleanup OK and names its source" {
  local own; own=$(issue acme/r#1 CLOSED)
  rm "$GQL/acme.r.1.blocking"
  issue acme/r#5 OPEN
  links "$(url acme/r#5)" "$own"
  run_sweep
  [ "$(sweep_lines)" = "$(printf '%s\n' \
    "sweep=$(url acme/r#5) via=description sibling=0" \
    "step=sweep result=incomplete count=1 unread=blocked-by")" ]
  [ "${lines[-1]}" = "result=OK pr=7 branch=feature" ]
  [[ $stderr == *"what $(url acme/r#1) blocks, result=ERROR reason=issue-query"* ]]

  blocks acme/r#1; rm "$GQL/acme.r.5"
  run_sweep
  [ "$(sweep_lines)" = "step=sweep result=incomplete count=0 unread=description" ]

  rm "$GQL/links"
  run_sweep
  [ "$(sweep_lines)" = "step=sweep result=incomplete count=0 unread=closes,blocked-by,description" ]
  [ "${lines[-1]}" = "result=OK pr=7 branch=feature" ]
}

@test "a linked issue that cannot be seen leaves a non-match unknown" {
  issue acme/r#5 OPEN acme/r#200
  links "$(url acme/r#5)" "$(issue acme/r#1 CLOSED acme/r#100)" null
  run_sweep
  [ "$(sweep_lines)" = "$(printf '%s\n' \
    "sweep=$(url acme/r#5) via=description sibling=unknown" \
    "step=sweep result=incomplete count=1 unread=closes,blocked-by")" ]
}

# --- --retrospective -----------------------------------------------------------

run_retrospective() {
  run --separate-stderr bash -c 'cd "$1" && "$2" acme/r 7 --retrospective' _ "$CHECKOUT" "$POST_MERGE"
}

@test "--retrospective prints the prompt after the steps, with the result line last" {
  pr MERGED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  run_retrospective
  [ "${lines[4]}" = "step=remote result=by-repo" ]
  [ "${lines[5]}" = "step=sweep result=ok count=0" ]
  [ "${lines[6]}" = "── retrospective ──" ]
  [[ ${lines[7]} =~ ^usage-[0-9a-f]{16}$ ]]
  [[ ${lines[8]} == script=/*/write-retrospective.sh ]]
  [ "${lines[9]}" = "## The prompt" ]
  [ "${lines[-1]}" = "result=OK pr=7 branch=feature" ]
}

@test "--retrospective prints the prompt on a close without a merge, and not on an open PR" {
  pr CLOSED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  run_retrospective
  [ "${lines[0]}" = "── retrospective ──" ]
  [ "${lines[-1]}" = "result=NOT-MERGED state=CLOSED auto_merge=none" ]
  pr OPEN scheduled
  run_retrospective
  [ "$output" = "result=NOT-MERGED state=OPEN auto_merge=scheduled" ]
}

@test "any other third argument is refused" {
  run "$POST_MERGE" acme/r 7 --retro
  [ "$output" = "result=ERROR reason=bad-args" ]
}

@test "write-retrospective.sh accepts the nonce the section printed" {
  load retrospective-nonce
  pr CLOSED; settings true true
  feature "$CHECKOUT/.worktrees/feature"
  run_retrospective
  accepts_printed_nonce "$output"
}
