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
# Every command merges `head` only, so GitHub refuses it once the PR has moved.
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
# shellcheck source=./lib-merge.sh
. "$HERE/lib-merge.sh"

fail() { echo "result=ERROR reason=$1"; exit 0; }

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

# Requests the asynchronous merge, then polls it until it settles.
stack_command() {
  merge_async_args
  # `s=` clears the answer an earlier block left in the operator's shell.
  # shellcheck disable=SC2016  # the operator's shell expands these
  printf 's=; r=$(gh %s) && u=$(jq -r '\''.details.uuid // empty'\'' <<<"$r") || u=\n' \
    "${MERGE_ARGS[*]}"
  # shellcheck disable=SC2016
  printf 'for i in $(seq 40); do [ -n "$u" ] || break; s=$(gh api %s/$u --jq '\''.status + " " + (.details.sha // .details.message // "")'\''); case $s in pending*) sleep 3 ;; *) break ;; esac; done; echo "${s:-$r}"\n' \
    "repos/$REPO/pulls/$N/merge-async"
}

LINES_OUT=""; COMMANDS=""
for url in "${PRS[@]}"; do
  compose_merge "$url"
  LINES_OUT+="$(merge_pr_line "$url")"$'\n'"$CHECKS"
  case "$FORM" in
    none)  ;;
    stack) COMMANDS+="$(stack_command)"$'\n' ;;
    *)     pr_merge_args
           COMMANDS+="gh ${MERGE_ARGS[*]}"$'\n' ;;
  esac
done

printf '%s' "$LINES_OUT"
[ -z "$COMMANDS" ] || printf '── command ──\n%s' "$COMMANDS"
echo "result=OK"
