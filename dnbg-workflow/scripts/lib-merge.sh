#!/usr/bin/env bash
# The merge of a PR, chosen from GitHub's state, as fields, which merge-command.sh
# prints as a command. Sourced, never executed.
# merge-command.sh's header says how the form is chosen.
#
# The caller defines `fail <reason>`, which prints `result=ERROR reason=<reason>`
# and exits, and sets METHOD (empty, or squash|merge|rebase) and ACCEPT_UNKNOWN
# (0 or 1).

LIB_MERGE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=./lib-approval.sh
. "$LIB_MERGE_DIR/lib-approval.sh"

# The URL's parts go into a command, printed for a shell or run, so only
# characters GitHub allows in a name get through.
PR_URL='^https://github\.com/([A-Za-z0-9_-]+/[A-Za-z0-9._-]+)/pull/([1-9][0-9]*)$'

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
  out=$("$LIB_MERGE_DIR/fetch-pr-state.sh" "$1" "$2") || fail pr-state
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
  verdict=$("$LIB_MERGE_DIR/pr-verdict.sh" "$1" "$2") || fail pr-verdict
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

# The merge of the PR at <PR URL>, which matches PR_URL, as these fields:
#   REPO, N           the PR
#   FORM              plain|auto|after-checks|stack|none
#   WHY               the reason for `none`, else empty
#   HEAD              the head the merge is for
#   DECIDED           the URL of the PR whose state chose FORM
#   READY             now|after-checks|no
#   USE_METHOD        squash|merge|rebase
#   DELETE_BRANCH     true when the merge asks GitHub to delete the branch,
#                     which a repo deleting branches on merge does itself
#   CHECKS            the `check=` lines, each ending in a newline
# It calls `fail` on a failed read.
compose_merge() {  # <PR URL>
  local in_stack below n worst stack
  [[ "$1" =~ $PR_URL ]] || fail bad-args
  REPO="${BASH_REMATCH[1]}"; N="${BASH_REMATCH[2]}"
  read_repo "$REPO"
  stack=$("$LIB_MERGE_DIR/stack-prs.sh" "$REPO" "$N") || fail stack-read
  [[ "$stack" =~ ^result=OK\ stack=([0-9]+|none)\ below=([0-9,]+|none)\  ]] || fail stack-read
  in_stack="${BASH_REMATCH[1]#none}"; below="${BASH_REMATCH[2]#none}"

  # Bottom to top, so the first PR at the worst rank is the lowest.
  CHECKS=""; worst=-1; WHY=""; DECIDED=""
  for n in ${below//,/ } "$N"; do
    assess "$REPO" "$n" "$([ -n "$in_stack" ] || echo "$DEFAULT")" "$(( worst < 3 ))"
    if [ "$RANK" -gt "$worst" ]; then
      worst=$RANK; WHY="$REASON"; DECIDED="https://github.com/$REPO/pull/$n"
    fi
  done
  # HEAD is the last PR assessed, which is this one.

  case "$worst" in 3) READY=no ;; 2) READY=after-checks ;; *) READY=now ;; esac
  if [ "$worst" = 3 ]; then FORM=none
  elif [ -n "$in_stack" ]; then FORM=stack
  elif [ "$worst" = 2 ] && [ "$AUTO" = true ]; then FORM=auto; READY=now
  elif [ "$worst" = 2 ]; then FORM=after-checks
  else FORM=plain
  fi
  if [ "$DELETES" = true ]; then DELETE_BRANCH=false; else DELETE_BRANCH=true; fi
}

# The `pr=` line of the merge compose_merge last set.
merge_pr_line() {  # <PR URL>
  echo "pr=$1 form=$FORM reason=${WHY:-none} head=$HEAD decided_by=$DECIDED ready=$READY"
}

# The argv of `gh pr merge` for a plain, auto or after-checks merge, pinned to
# the head assessed, so GitHub refuses it once the PR has moved.
pr_merge_args() {
  MERGE_ARGS=(pr merge "$N" --repo "$REPO" "--$USE_METHOD" --match-head-commit "$HEAD")
  [ "$DELETE_BRANCH" = false ] || MERGE_ARGS+=(--delete-branch)
  [ "$FORM" != auto ] || MERGE_ARGS+=(--auto)
}

# The argv of `gh api` requesting a stack's asynchronous merge.
merge_async_args() {
  MERGE_ARGS=(api --method PUT "repos/$REPO/pulls/$N/merge-async"
              -f "merge_method=$USE_METHOD" -f "sha=$HEAD")
}
