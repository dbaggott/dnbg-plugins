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

@test "an issue is filed as the role's App by default" {
  run --separate-stderr "$FILE_ISSUE" author acme/r --title x
  [ "$status" -eq 0 ]
  [ "$(created)" = "gh issue create --repo acme/r --title x token=$STUB_TOKEN" ]
  [ "$stderr" = "as-role.sh: result=OK as=agent-author-t fallback=none" ]
}

@test "in a listed repo it is filed under the operator's login, whatever token is around" {
  export DNBG_WORKFLOW_ISSUES_AS_OPERATOR='other/x , Acme/R'
  local repo
  for repo in acme/r ACME/r github.com/acme/r https://github.com/acme/r.git; do
    : > "$NET_LOG"
    GH_TOKEN=stale GITHUB_TOKEN=stale run --separate-stderr "$FILE_ISSUE" author "$repo" --title 'a b'
    [ "$status" -eq 0 ]
    [ "$(created)" = "gh issue create --repo $repo --title a b token=none" ]
    [ "$stderr" = "file-issue.sh: result=OK as=operator-login" ]
  done
}

@test "a repo that is not listed, and another role, keep the App" {
  configure_role orchestrator 43 agent-orchestrator-t
  export DNBG_WORKFLOW_ISSUES_AS_OPERATOR=acme/r
  local call
  for call in 'author acme/r2' 'author acme/other' 'orchestrator acme/r'; do
    : > "$NET_LOG"
    # shellcheck disable=SC2086  # a role and a repo
    run "$FILE_ISSUE" $call --title x
    [ "$status" -eq 0 ]
    [[ "$(created)" == *"token=$STUB_TOKEN" ]]
  done
}

@test "a list that cannot be used files as the App, and says so" {
  local bad
  for bad in acme 'acme/r other/x' 'acme/*' 'acme/r,' 'a/b/c'; do
    : > "$NET_LOG"
    DNBG_WORKFLOW_ISSUES_AS_OPERATOR="$bad" run --separate-stderr "$FILE_ISSUE" author acme/r --title x
    [ "$status" -eq 0 ]
    [[ "$(created)" == *"token=$STUB_TOKEN" ]]
    [[ "$stderr" == *"issues_as_operator '$bad' is unusable"* ]] || { echo "$bad: $stderr"; false; }
  done
}

@test "with no login of the operator's, nothing is filed" {
  printf '#!/bin/sh\necho "gh $*" >> "$NET_LOG"\nexit 1\n' > "$STUB/gh"
  DNBG_WORKFLOW_ISSUES_AS_OPERATOR=acme/r run "$FILE_ISSUE" author acme/r --title x
  [ "$status" -eq 125 ]
  [[ "$output" == *"file-issue.sh: result=ERROR reason=operator-auth"* ]]
  run created
  [ "$status" -ne 0 ]
}
