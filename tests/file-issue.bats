#!/usr/bin/env bats
#
# Tests for the filing script: which login an issue is filed under, with the
# forge stubbed (role-tree.bash).

bats_require_minimum_version 1.5.0
load role-tree

setup() {
  make_role_tree
  stub_forge
  FILE_ISSUE="$TREE/scripts/file-issue.sh"
  add_role author operator
  add_role orchestrator operator
  configure_role author 42 agent-author-t
}

created() { grep '^gh issue create' "$NET_LOG"; }

@test "a role's issue is filed as its App, in a listed repo too" {
  configure_role orchestrator 43 agent-orchestrator-t
  export DNBG_WORKFLOW_ISSUES_AS_OPERATOR=acme/r
  local role
  for role in author orchestrator; do
    : > "$NET_LOG"
    run --separate-stderr "$FILE_ISSUE" "$role" acme/r --title x
    [ "$status" -eq 0 ]
    [ "$(created)" = "gh issue create --repo acme/r --title x token=$STUB_TOKEN" ]
    [ "$stderr" = "as-role.sh: result=OK as=agent-$role-t fallback=none" ]
  done
}

@test "operator files under the operator's login in a listed repo, whatever token is around" {
  export DNBG_WORKFLOW_ISSUES_AS_OPERATOR='other/x , Acme/R'
  local repo
  for repo in acme/r ACME/r github.com/acme/r https://github.com/acme/r.git; do
    : > "$NET_LOG"
    GH_TOKEN=stale GITHUB_TOKEN=stale run --separate-stderr "$FILE_ISSUE" operator "$repo" --title 'a b'
    [ "$status" -eq 0 ]
    [ "$(created)" = "gh issue create --title a b --repo $repo token=none" ]
    [ "$stderr" = "file-issue.sh: result=OK as=operator-login" ]
  done
}

@test "a second repo among the flags doesn't win over the one that was checked" {
  DNBG_WORKFLOW_ISSUES_AS_OPERATOR=acme/r run "$FILE_ISSUE" operator acme/r --title x --repo acme/other
  [ "$status" -eq 0 ]
  [ "$(created)" = "gh issue create --title x --repo acme/other --repo acme/r token=none" ]
}

@test "operator files nothing in a repo that is not listed" {
  local repo
  run "$FILE_ISSUE" operator acme/r --title x
  [ "$status" -eq 125 ]
  for repo in acme/r2 acme/other xacme/r acme; do
    DNBG_WORKFLOW_ISSUES_AS_OPERATOR=acme/r run "$FILE_ISSUE" operator "$repo" --title x
    [ "$status" -eq 125 ]
    [[ "$output" == *"file-issue.sh: result=ERROR reason=not-listed"* ]]
  done
  run created
  [ "$status" -ne 0 ]
}

@test "operator files nothing on a list that cannot be used, and says so" {
  local bad
  for bad in acme 'acme/r other/x' 'acme/*' 'acme/r,' 'a/b/c'; do
    DNBG_WORKFLOW_ISSUES_AS_OPERATOR="$bad" run "$FILE_ISSUE" operator acme/r --title x
    [ "$status" -eq 125 ]
    [[ "$output" == *"issues_as_operator '$bad' is unusable"* ]] || { echo "$bad: $output"; false; }
  done
  run created
  [ "$status" -ne 0 ]
}

@test "operator files nothing when their own login cannot be read" {
  printf '#!/bin/sh\necho "gh $*" >> "$NET_LOG"\nexit 1\n' > "$STUB/gh"
  DNBG_WORKFLOW_ISSUES_AS_OPERATOR=acme/r run "$FILE_ISSUE" operator acme/r --title x
  [ "$status" -eq 125 ]
  [[ "$output" == *"file-issue.sh: result=ERROR reason=operator-auth"* ]]
  run created
  [ "$status" -ne 0 ]
}
