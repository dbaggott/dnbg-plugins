#!/usr/bin/env bash
# Whether a PR's head is approved, by `git-workflow`'s `references/approval.md`,
# read off a `result=OK` line from pr-verdict.sh. Sourced, never executed.

verdict_field() {  # <pr-verdict.sh line> <field>
  printf '%s\n' " ${1#result=OK} " | sed -n "s/.* $2=\([^ ]*\) .*/\1/p"
}

# Prints approved, not-approved or reviewed-after-head-unknown. The last is a PR
# approved in every other field, so a caller that accepts it accepts only the
# missing date.
approval_of() {  # <pr-verdict.sh line>
  case "$(verdict_field "$1" verdict) $(verdict_field "$1" at_head) $(verdict_field "$1" review_decision)" in
    "APPROVED 1 "|"APPROVED 1 APPROVED") ;;
    *) echo not-approved; return 0 ;;
  esac
  case "$(verdict_field "$1" reviewed_after_head)" in
    1)       echo approved ;;
    unknown) echo reviewed-after-head-unknown ;;
    *)       echo not-approved ;;
  esac
}
