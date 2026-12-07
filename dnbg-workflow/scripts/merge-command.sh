#!/usr/bin/env bash
# The merge command to hand the operator for a PR, chosen from GitHub's state.
# Read-only: it prints the command and runs nothing.
#
#   merge-command.sh --pr=<PR URL> [--pr=<PR URL>…] [--method=squash|merge|rebase] \
#     [--accept-unknown-review]
#
# Several `--pr` are sibling PRs in merge order. Prints, then exits 0:
#   pr=<URL> form=plain|auto|after-checks|stack|none reason=<reason|none> head=<sha> decided_by=<PR URL> ready=now|after-checks|no
#   check=failure|cancelled|pending pr=<PR URL> name=<name>
#   ── command ──
#   <the command of each PR that has one, in the order given>
#   result=OK
# A failed read prints one line alone, whichever PR it was for:
#   result=ERROR reason=bad-args|unsupported-forge|repo-query|pr-state|pr-verdict|stack-read
#
# The `check=` lines follow their `pr=` line, and cover the PRs below it in its
# stack too. With no command at all, the `── command ──` header is left out.
#
# FORM, from fetch-pr-state.sh's merge status:
#   clean, unstable                                      plain
#   blocked on checks_running or checks_expected         auto where the repo allows
#                                                        auto-merge, else after-checks
#   blocked on anything else                             none, reason=<cause>
#   behind, dirty, unrecognised                          none, reason=<status>
#   indeterminate                                        re-read for up to 30 seconds,
#                                                        then none, reason=indeterminate
# Ahead of those come `not-approved` and `reviewed-after-head-unknown`
# (lib-approval.sh), then `waits-on-base`: a PR in no stack whose base is not the
# default branch would merge into that branch.
#
# A PR in a GitHub stack gets `stack`, the asynchronous merge, since GitHub
# refuses `gh pr merge` there. It lands the open PRs below too, so the worst
# state among them all decides.
#
# `decided_by` is the PR whose state chose the form: in a stack, the lowest one
# that is unapproved or not mergeable, or, when there is none, the lowest one in
# the worst state. `ready` is whether the command works now, only once required
# checks pass, or that there is none.
#
# `--accept-unknown-review` lifts `reviewed-after-head-unknown` alone, for every
# PR read. `--method` applies in each repo that allows that method. Elsewhere, and
# without it, the method is the first allowed of squash, merge and rebase.
#
# ⚠️ THE FORGE IS ASSUMED TO BE GITHUB: the `FORGE` guard
# below refuses any other forge.
set -euo pipefail
unset GH_TOKEN

HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib-approval.sh
. "$HERE/lib-approval.sh"

fail() { echo "result=ERROR reason=$1"; exit 0; }

# The URL's parts go into a command the operator pastes into a shell, so only
# characters GitHub allows in a name get through.
PR_URL='^https://github\.com/([A-Za-z0-9_-]+/[A-Za-z0-9._-]+)/pull/([1-9][0-9]*)$'
PRS=(); METHOD=""; ACCEPT_UNKNOWN=0
for arg in "$@"; do
  case "$arg" in
    --pr=*) [[ "${arg#--pr=}" =~ $PR_URL ]] || fail bad-args
            PRS+=("${arg#--pr=}") ;;
    --method=squash|--method=merge|--method=rebase) METHOD="${arg#--method=}" ;;
    --accept-unknown-review) ACCEPT_UNKNOWN=1 ;;
    *) fail bad-args ;;
  esac
done
[ "${#PRS[@]}" -gt 0 ] || fail bad-args

FORGE="${FORGE:-github}"
[ "$FORGE" = github ] || fail unsupported-forge

# Sets DEFAULT, AUTO, DELETES and USE_METHOD. GitHub leaves the merge settings
# out for a caller without push access, so an absent one is a failed read.
read_repo() {  # <owner/repo>
  local fields
  fields=$(gh api "repos/$1" 2>/dev/null | jq -r --arg m "$METHOD" '
    def flag($k): if .[$k] | type == "boolean" then .[$k] else error("no \($k)") end;
    [ (if flag("allow_squash_merge") then "squash" else empty end),
      (if flag("allow_merge_commit") then "merge" else empty end),
      (if flag("allow_rebase_merge") then "rebase" else empty end) ] as $allowed
    | [ .default_branch // error("no default_branch"),
        flag("allow_auto_merge"), flag("delete_branch_on_merge"),
        (if $allowed | any(. == $m) then $m else $allowed[0] // error("no method") end) ]
    | join(" ")' 2>/dev/null) && [ -n "$fields" ] || fail repo-query
  read -r DEFAULT AUTO DELETES USE_METHOD <<<"$fields"
}

# Sets STATE, MERGE (`<status> <cause>`), STATE_HEAD and BASE. The object carries
# every review and comment body, so it is split with `read` and cut to the fields
# used here: bash's `${x%%pattern}` takes seconds on a long string.
read_state() {  # <owner/repo> <n>
  local out result=""
  out=$("$HERE/fetch-pr-state.sh" "$1" "$2") || fail pr-state
  { IFS= read -r STATE; IFS= read -r result; } <<<"$out" || fail pr-state
  [[ "$result" == "result=OK "* ]] || fail pr-state
  STATE=$(jq -c '{head, base, merge, checks}' <<<"$STATE")
  MERGE=$(jq -r '"\(.merge.status) \(.merge.cause)"' <<<"$STATE")
  STATE_HEAD=$(jq -r '.head' <<<"$STATE")
  BASE=$(jq -r '.base' <<<"$STATE")
  [ -n "$BASE" ] || fail pr-state
}

# How far one PR is from merging: RANK 0 clean, 1 unstable, 2 required checks
# outstanding, 3 not mergeable, with REASON set at 3. Sets HEAD too, and appends
# the PR's checks to CHECKS.
#
# <required base> is empty in a stack. <settle> is 0 once a lower PR has already
# ruled the command out, when waiting for GitHub to answer would change nothing.
assess() {  # <owner/repo> <n> <required base> <settle>
  local verdict approval deadline checks
  verdict=$("$HERE/pr-verdict.sh" "$1" "$2") || fail pr-verdict
  case "$verdict" in "result=OK "*) ;; *) fail pr-verdict ;; esac
  HEAD=$(verdict_field "$verdict" head)
  approval=$(approval_of "$verdict")
  [ "$approval $ACCEPT_UNKNOWN" = "reviewed-after-head-unknown 1" ] && approval=approved

  read_state "$1" "$2"
  RANK=3; REASON=""
  if [ "$approval" != approved ]; then
    REASON="$approval"
  elif [ -n "$3" ] && [ "$BASE" != "$3" ]; then
    REASON=waits-on-base
  elif [ "$4" = 1 ]; then
    deadline=$(( $(date +%s) + 30 ))
    while [ "${MERGE%% *}" = indeterminate ] && [ "$(date +%s)" -lt "$deadline" ]; do
      sleep 5
      read_state "$1" "$2"
    done
  fi
  # A push since the verdict was read: this state belongs to an unreviewed head.
  [ -n "$REASON" ] || [ "$STATE_HEAD" = "$HEAD" ] || REASON=not-approved

  if [ -z "$REASON" ]; then
    case "$MERGE" in
      "clean "*)    RANK=0 ;;
      "unstable "*) RANK=1 ;;
      "blocked checks_running"|"blocked checks_expected") RANK=2 ;;
      "blocked "*)  REASON="${MERGE#* }" ;;
      *)            REASON="${MERGE%% *}" ;;
    esac
  fi
  # A check's name is free text, so it is kept to one line.
  checks=$(jq -r --arg url "https://github.com/$1/pull/$2" '
    .checks[] | select(.state == "failure" or .state == "cancelled" or .state == "pending")
    | "check=\(.state) pr=\($url) name=\(.name | gsub("\\s+"; " "))"' <<<"$STATE")
  [ -z "$checks" ] || CHECKS+="$checks"$'\n'
}

stack_command() {  # <owner/repo> <n> <head>
  local api="repos/$1/pulls/$2/merge-async"
  # `s=` clears the answer an earlier block left in the operator's shell.
  # shellcheck disable=SC2016  # the operator's shell expands these
  printf 's=; r=$(gh api --method PUT %s -f merge_method=%s -f sha=%s) && u=$(jq -r '\''.details.uuid // empty'\'' <<<"$r") || u=\n' \
    "$api" "$USE_METHOD" "$3"
  # shellcheck disable=SC2016
  printf 'for i in $(seq 40); do [ -n "$u" ] || break; s=$(gh api %s/$u --jq '\''.status + " " + (.details.sha // .details.message // "")'\''); case $s in pending*) sleep 3 ;; *) break ;; esac; done; echo "${s:-$r}"\n' \
    "$api"
}

LINES_OUT=""; COMMANDS=""
for url in "${PRS[@]}"; do
  [[ "$url" =~ $PR_URL ]]
  REPO="${BASH_REMATCH[1]}"; N="${BASH_REMATCH[2]}"
  read_repo "$REPO"
  STACK=$("$HERE/stack-prs.sh" "$REPO" "$N") || fail stack-read
  [[ "$STACK" =~ ^result=OK\ stack=([0-9]+|none)\ below=([0-9,]+|none)\  ]] || fail stack-read
  IN_STACK="${BASH_REMATCH[1]#none}"; BELOW="${BASH_REMATCH[2]#none}"

  # Bottom to top, so the first PR at the worst rank is the lowest.
  CHECKS=""; WORST=-1; WHY=""; DECIDED=""
  for n in ${BELOW//,/ } "$N"; do
    assess "$REPO" "$n" "$([ -n "$IN_STACK" ] || echo "$DEFAULT")" "$(( WORST < 3 ))"
    if [ "$RANK" -gt "$WORST" ]; then
      WORST=$RANK; WHY="$REASON"; DECIDED="https://github.com/$REPO/pull/$n"
    fi
  done

  case "$WORST" in 3) READY=no ;; 2) READY=after-checks ;; *) READY=now ;; esac
  if [ "$WORST" = 3 ]; then FORM=none
  elif [ -n "$IN_STACK" ]; then FORM=stack
  elif [ "$WORST" = 2 ] && [ "$AUTO" = true ]; then FORM=auto; READY=now
  elif [ "$WORST" = 2 ]; then FORM=after-checks
  else FORM=plain
  fi

  # HEAD is the last PR assessed, which is this one.
  LINES_OUT+="pr=$url form=$FORM reason=${WHY:-none} head=$HEAD decided_by=$DECIDED ready=$READY"$'\n'"$CHECKS"
  case "$FORM" in
    none)  ;;
    stack) COMMANDS+="$(stack_command "$REPO" "$N" "$HEAD")"$'\n' ;;
    *)     COMMANDS+="gh pr merge $N --repo $REPO --$USE_METHOD"
           [ "$DELETES" = true ] || COMMANDS+=" --delete-branch"
           [ "$FORM" != auto ] || COMMANDS+=" --auto"
           COMMANDS+=$'\n' ;;
  esac
done

printf '%s' "$LINES_OUT"
[ -z "$COMMANDS" ] || printf '── command ──\n%s' "$COMMANDS"
echo "result=OK"
