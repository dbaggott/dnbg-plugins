#!/usr/bin/env bash
# Print the prompt for one dispatch of an author, a shepherd or a reviewer. The caller decides which
# facts apply; the wording, the order of the lines, and which parts exclude
# each other are here.
#
#   dispatch-prompt.sh author --issue=<URL> [<issue part>…] [--issue=<URL> …]…
#     [--base=<branch> --base-pr=<PR URL>] [--worktree=<path>]
#     [--pr=<PR URL> --branch=<branch> [--worktree=<path>]]…
#     [<died part>…] --draft-dir=<path>
#   dispatch-prompt.sh shepherd --pr=<PR URL> --branch=<branch> [--worktree=<path>]
#     [--pr=<PR URL> …]… [--issue=<URL>]… [<died part>…] --draft-dir=<path>
#   dispatch-prompt.sh reviewer --issue=<URL>… --draft-dir=<path>
#   dispatch-prompt.sh reviewer --pr=<PR URL> --draft-dir=<path>
#
# Several `--issue` on an author or a reviewer are one set resolved by one PR.
# Several `--pr` are sibling PRs, for a shepherd in merge order. An author's
# `--pr` is an open PR it continues, and a reviewer's the one PR it reviews. A `--worktree` belongs to the `--pr` before
# it; an author's may come before any, for work with no PR yet.
# `--base` is the branch to stack on, and `--base-pr` the PR it belongs to.
#
# An issue part applies to the `--issue` before it, and with several issues the
# printed line names that issue:
#   --check[=<recipe>]        an operator check before review is declared; in a
#                             set, one that has not cleared needs its recipe
#   --check-cleared=<row URL> it cleared, at this row
#   --check-pending=<row URL> a feedback row nothing has reworked to;
#                             repeatable, in order
#   --step=<text>             an operator step not confirmed done; repeatable
#   --promote=<row URL>       a decided row the body does not carry; repeatable
# `--check-cleared` and `--check-pending` each imply `--check`, and exclude each
# other on one issue.
#
# A died part is for replacing an agent that died mid-task. Each of the last
# three implies `--died`:
#   --died                    nothing more to say about it
#   --unpushed=<commits>      commits it left unpushed; needs a `--worktree`,
#                             and with several says which each is in
#   --answering=<review URL>  the review it was answering
#   --created=<text>          scratch issues and labels it created
#
# On success the first line is `result=OK`, and every line after it is the
# prompt, whose last line is `Your draft directory: <path>`. Otherwise the one
# line is `result=ERROR reason=bad-args`, with what is wrong on stderr. Exits 0
# either way.
#
# Reads nothing and writes nothing but its output.
set -euo pipefail

fail() { echo "result=ERROR reason=bad-args"; echo "dispatch-prompt.sh: $1" >&2; exit 0; }

ROLE="${1:-}"
case "$ROLE" in
  author|shepherd|reviewer) shift ;;
  *) fail "the first argument is author, shepherd or reviewer" ;;
esac

# Per-issue parts, indexed as ISSUES is, and per-PR ones, indexed as PRS is.
ISSUES=(); CHECK=(); RECIPE=(); CLEARED=(); PENDING=(); PROMOTE=()
PRS=(); BRANCHES=(); WORKTREES=()
STEPS=(); STEP_ISSUE=()
BASE=""; BASE_PR=""; LONE_WORKTREE=""; TREES=0; DRAFT_DIR=""
DIED=0; UNPUSHED=""; ANSWERING=""; CREATED=""
I=-1; P=-1

once() { [ -z "$1" ] || fail "$FLAG is given twice"; }
url() {  # <kind: issues|pull|any>
  local re='^https://github\.com/[^/[:space:]]+/[^/[:space:]]+/'
  case "$1" in
    any) re+='[^[:space:]]+$' ;;
    *) re+="$1/[1-9][0-9]*\$" ;;
  esac
  [[ "$VAL" =~ $re ]] || fail "$FLAG needs a GitHub URL of its kind, not: $VAL"
}

for arg in "$@"; do
  FLAG="${arg%%=*}"; VAL=""
  case "$arg" in
    --check|--died) ;;
    --died=*) fail "--died takes no value" ;;
    --*=?*) VAL="${arg#*=}" ;;
    *) fail "not a flag with a value: $arg" ;;
  esac
  case "$ROLE:$FLAG" in
    *:--issue|*:--draft-dir) ;;
    author:*|reviewer:--pr|shepherd:--pr|shepherd:--branch|shepherd:--worktree) ;;
    shepherd:--died|shepherd:--unpushed|shepherd:--answering|shepherd:--created) ;;
    *) fail "$ROLE takes no $FLAG" ;;
  esac
  case "$FLAG" in
    --check|--check-cleared|--check-pending|--step|--promote)
      [ "$I" -ge 0 ] || fail "$FLAG comes after the --issue it applies to" ;;
  esac
  case "$FLAG" in
    --issue)
      url issues; I=$((I + 1)); ISSUES[I]="$VAL"
      CHECK[I]=0; RECIPE[I]=""; CLEARED[I]=""; PENDING[I]=""; PROMOTE[I]="" ;;
    --check) once "${RECIPE[I]}"; CHECK[I]=1; RECIPE[I]="$VAL" ;;
    --check-cleared) url any; once "${CLEARED[I]}"; CHECK[I]=1; CLEARED[I]="$VAL" ;;
    --check-pending) url any; CHECK[I]=1; PENDING[I]="${PENDING[I]:+${PENDING[I]}, }$VAL" ;;
    --step) STEPS+=("$VAL"); STEP_ISSUE+=("${ISSUES[I]}") ;;
    --promote) url any; PROMOTE[I]="${PROMOTE[I]:+${PROMOTE[I]}, }$VAL" ;;
    --pr)
      url pull; P=$((P + 1)); PRS[P]="$VAL"; BRANCHES[P]=""; WORKTREES[P]="" ;;
    --branch)
      [ "$P" -ge 0 ] || fail "--branch comes after the --pr it belongs to"
      once "${BRANCHES[P]}"; BRANCHES[P]="$VAL" ;;
    --worktree)
      TREES=$((TREES + 1))
      if [ "$P" -ge 0 ]; then
        once "${WORKTREES[P]}"; WORKTREES[P]="$VAL"
      else
        [ "$ROLE" = author ] || fail "--worktree comes after the --pr it belongs to"
        once "$LONE_WORKTREE"; LONE_WORKTREE="$VAL"
      fi ;;
    --base) once "$BASE"; BASE="$VAL" ;;
    --base-pr) url pull; once "$BASE_PR"; BASE_PR="$VAL" ;;
    --died) DIED=1 ;;
    --unpushed) once "$UNPUSHED"; DIED=1; UNPUSHED="$VAL" ;;
    --answering) url any; once "$ANSWERING"; DIED=1; ANSWERING="$VAL" ;;
    --created) once "$CREATED"; DIED=1; CREATED="$VAL" ;;
    --draft-dir) once "$DRAFT_DIR"; DRAFT_DIR="$VAL" ;;
    *) fail "unknown flag: $FLAG" ;;
  esac
done

N=${#ISSUES[@]}
[ -n "$DRAFT_DIR" ] || fail "--draft-dir is required"
if [ "$ROLE" = shepherd ]; then
  [ "$P" -ge 0 ] || fail "a shepherd needs a --pr"
elif [ "$ROLE" = reviewer ] && [ "$P" -ge 0 ]; then
  [ "$N" -eq 0 ] || fail "a reviewer takes --issue or --pr, not both"
  [ "$P" -eq 0 ] || fail "a reviewer takes one --pr; dispatch one reviewer per PR"
else
  [ "$N" -gt 0 ] || fail "$ROLE needs an --issue"
fi
for (( i = 0; i <= P; i++ )); do
  [ "$ROLE" = reviewer ] || [ -n "${BRANCHES[i]}" ] || fail "${PRS[i]} needs its --branch"
done
[ -z "$BASE$BASE_PR" ] || { [ -n "$BASE" ] && [ -n "$BASE_PR" ]; } \
  || fail "--base and --base-pr go together"
[ -z "$UNPUSHED" ] || [ "$TREES" -gt 0 ] || fail "--unpushed needs the --worktree the commits are in"
ANY_CHECK=0
for (( i = 0; i < N; i++ )); do
  [ -z "${CLEARED[i]}" ] || [ -z "${PENDING[i]}" ] \
    || fail "the check on ${ISSUES[i]} is either cleared or pending"
  [ "${CHECK[i]}" = 0 ] || ANY_CHECK=1
  if [ "$N" -gt 1 ] && [ "${CHECK[i]}" = 1 ] && [ -z "${CLEARED[i]}${RECIPE[i]}" ]; then
    fail "in a set, the check on ${ISSUES[i]} needs its recipe: --check=<recipe>"
  fi
done

ISSUE_LIST=""
for (( i = 0; i < N; i++ )); do ISSUE_LIST="${ISSUE_LIST:+$ISSUE_LIST, }${ISSUES[i]}"; done

author() {
  local when="when you're done" i on body tree
  [ "$ANY_CHECK" = 0 ] || when="once the operator's check before review clears"
  if [ "$N" -eq 1 ]; then
    echo "Resolve $ISSUE_LIST, send it to review $when, and auto-handle any reviewer feedback. The issue is already claimed under your session id."
  else
    echo "Resolve $ISSUE_LIST together in one PR whose description closes each of them, send it to review $when, and auto-handle any reviewer feedback. The issues are already claimed under your session id. Post each question on the issue it concerns."
  fi
  for (( i = 0; i < N; i++ )); do
    on=""; [ "$N" -eq 1 ] || on=" on ${ISSUES[i]}"
    if [ -n "${CLEARED[i]}" ]; then
      echo "The check$on cleared at ${CLEARED[i]}; do not stop for it."
      continue
    fi
    [ -z "${RECIPE[i]}" ] || echo "The recipe for the check$on: ${RECIPE[i]}"
    [ -z "${PENDING[i]}" ] \
      || echo "The check$on is pending: rework to these feedback rows in order, then stop for it again: ${PENDING[i]}."
  done
  if [ "${#STEPS[@]}" -gt 0 ]; then
    echo "Stop at each of these operator steps when the work reaches it: commit what you have, and push it unless the push is what needs the step, then post a \`Delegated question:\` that names the step and what you are about to do that needs it, with the options Done and Not yet:"
    for (( i = 0; i < ${#STEPS[@]}; i++ )); do
      on=""; [ "$N" -eq 1 ] || on="${STEP_ISSUE[i]}: "
      printf '%s\n' "- $on${STEPS[i]}"
    done
  fi
  [ -z "$BASE" ] \
    || echo "Stack your branch on $BASE of $BASE_PR, which resolves your blocker and is approved but not merged: open your PR against that branch."
  [ -z "$LONE_WORKTREE" ] || echo "The worktree from a predecessor is at $LONE_WORKTREE; continue there."
  for (( i = 0; i <= P; i++ )); do
    tree=""; [ -z "${WORKTREES[i]}" ] || tree=" Its worktree from a predecessor is at ${WORKTREES[i]}; continue there."
    echo "Continue ${PRS[i]}, which is already open for this work, on its branch ${BRANCHES[i]}.$tree"
  done
  died
  for (( i = 0; i < N; i++ )); do
    body="the issue body"; [ "$N" -eq 1 ] || body="the body of ${ISSUES[i]}"
    [ -z "${PROMOTE[i]}" ] || echo "Promote these decided rows into $body, linking each: ${PROMOTE[i]}."
  done
}

shepherd() {
  local i it="It resolves" are="which is" tree
  [ "$P" -eq 0 ] || it="They resolve"
  [ "$N" -le 1 ] || are="which are"
  if [ "$P" -eq 0 ]; then
    echo "Take ${PRS[0]} to merge, as its shepherd with the \`dnbg-workflow:shepherd\` skill, and auto-handle any reviewer feedback."
  else
    echo "Take these sibling PRs to merge, in this order, as their shepherd with the \`dnbg-workflow:shepherd\` skill, and auto-handle any reviewer feedback."
  fi
  [ "$N" -eq 0 ] || echo "$it $ISSUE_LIST, $are already claimed under your session id."
  if [ "$P" -eq 0 ]; then
    tree="."; [ -z "${WORKTREES[0]}" ] || tree=", and its worktree is at ${WORKTREES[0]}; continue there."
    echo "Its branch is ${BRANCHES[0]}$tree"
  else
    echo "Continue each on its branch, in its worktree where one is named:"
    for (( i = 0; i <= P; i++ )); do
      echo "- ${PRS[i]}: branch ${BRANCHES[i]}${WORKTREES[i]:+, worktree ${WORKTREES[i]}}"
    done
  fi
  died
}

died() {
  [ "$DIED" = 1 ] || return 0
  local where="its worktree"; [ "$TREES" -le 1 ] || where="its worktrees"
  printf '%s' "The author before you died mid-task."
  [ -z "$UNPUSHED" ] || printf ' %s' "It left unpushed commits in $where: $UNPUSHED."
  [ -z "$ANSWERING" ] || printf ' %s' "It was answering $ANSWERING."
  [ -z "$CREATED" ] || printf ' %s' "It created $CREATED, which are yours to clean up."
  echo
}

reviewer() {
  if [ "$P" -eq 0 ]; then
    echo "Review ${PRS[0]}, in \`reviewer\`'s PR mode."
  elif [ "$N" -eq 1 ]; then
    echo "Act as the reviewer on $ISSUE_LIST, in \`reviewer\`'s issue mode."
  else
    echo "Act as the reviewer on $ISSUE_LIST, one set resolved by one PR, in \`reviewer\`'s issue mode. Post the assignment comment on each issue, discover PRs from every issue, grade the PR against every issue's acceptance criteria, keep at most one issue wait, over the issues still open, and end once every issue is closed and no PR on any of them is open."
  fi
}

echo "result=OK"
"$ROLE"
echo "Your draft directory: $DRAFT_DIR"
