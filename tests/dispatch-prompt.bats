#!/usr/bin/env bats
#
# Tests for the prompts `orchestrate` dispatches its agents with. The script
# reads nothing, so each test is its arguments and what it prints.

PROMPT="${BATS_TEST_DIRNAME}/../dnbg-workflow/scripts/dispatch-prompt.sh"
A=https://github.com/o/r/issues/1
B=https://github.com/o/r/issues/2
P=https://github.com/o/r/pull/5
Q=https://github.com/o/s/pull/6
ROW="$A#issuecomment-10"
ROW2="$A#issuecomment-11"

# Run it, and check the shape every prompt has.
prompt() {
  run "$PROMPT" "$@" --draft-dir=/tmp/d.1
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "result=OK" ] || { echo "$output"; false; }
  [ "${lines[${#lines[@]}-1]}" = "Your draft directory: /tmp/d.1" ]
}
refused() {  # <text the reason carries> <args>...
  local want="$1"; shift
  run "$PROMPT" "$@"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "result=ERROR reason=bad-args" ] || { echo "$output"; false; }
  [[ "$output" == *"$want"* ]] || { echo "$output"; false; }
  [[ "$output" != *"Your draft directory"* ]]
}
has() { grep -qxF -- "$1" <<<"$output" || { echo "missing: $1"; echo "$output"; false; }; }

@test "author: one issue and nothing else" {
  prompt author --issue=$A
  [ "${#lines[@]}" -eq 3 ]
  has "Resolve $A, send it to review when you're done, and auto-handle any reviewer feedback. The issue is already claimed under your session id."
}

@test "author: a set is one PR closing every issue" {
  prompt author --issue=$A --issue=$B
  [ "${#lines[@]}" -eq 3 ]
  has "Resolve $A, $B together in one PR whose description closes each of them, send it to review when you're done, and auto-handle any reviewer feedback. The issues are already claimed under your session id. Post each question on the issue it concerns."
}

@test "author: a declared check replaces when you're done" {
  prompt author --issue=$A --check
  [ "${#lines[@]}" -eq 3 ]
  [[ "${lines[1]}" == *"send it to review once the operator's check before review clears, and"* ]]
  [[ "$output" != *"when you're done"* ]]
}

@test "author: a cleared check, and a pending one with its rows in order" {
  prompt author --issue=$A "--check-cleared=$ROW"
  [[ "${lines[1]}" == *"once the operator's check before review clears"* ]]
  has "The check cleared at $ROW; do not stop for it."
  prompt author --issue=$A "--check-pending=$ROW" "--check-pending=$ROW2"
  [[ "${lines[1]}" == *"once the operator's check before review clears"* ]]
  has "The check is pending: rework to these feedback rows in order, then stop for it again: $ROW, $ROW2."
}

@test "author: one issue's check cannot be both cleared and pending" {
  refused "$A is either cleared or pending" author --issue=$A "--check-cleared=$ROW" "--check-pending=$ROW2" --draft-dir=/d
  refused "$B is either cleared or pending" author --issue=$A --issue=$B --check=r "--check-pending=$ROW" "--check-cleared=$ROW2" --draft-dir=/d
}

@test "author: in a set, one check can be cleared and another pending, each naming its issue" {
  prompt author --issue=$A "--check-cleared=$ROW" --issue=$B '--check=run `npm start`' "--check-pending=$B#issuecomment-3"
  has "The check on $A cleared at $ROW; do not stop for it."
  has "The recipe for the check on $B: run \`npm start\`"
  has "The check on $B is pending: rework to these feedback rows in order, then stop for it again: $B#issuecomment-3."
}

@test "author: in a set, a check that has not cleared needs its recipe" {
  refused "$B needs its recipe" author --issue=$A --issue=$B --check --draft-dir=/d
  refused "$A needs its recipe" author --issue=$A "--check-pending=$ROW" --issue=$B --draft-dir=/d
}

@test "author: operator steps are listed as given, and in a set under their issue" {
  local step='run `x` & "$HOME" it'\''s \n'
  prompt author --issue=$A "--step=$step" --step=two
  [[ "$output" == *"Stop at each of these operator steps when the work reaches it: "*"\`Delegated question:\`"*"with the options Done and Not yet:"* ]]
  has "- $step"
  has "- two"
  prompt author --issue=$A "--step=$step" --issue=$B --step=two
  has "- $A: $step"
  has "- $B: two"
}

@test "author: rows to promote, and in a set whose body they go in" {
  prompt author --issue=$A "--promote=$ROW" "--promote=$ROW2"
  has "Promote these decided rows into the issue body, linking each: $ROW, $ROW2."
  prompt author --issue=$A --issue=$B "--promote=$B#issuecomment-3"
  has "Promote these decided rows into the body of $B, linking each: $B#issuecomment-3."
}

@test "author: the stack base, the PR to continue and its worktree" {
  prompt author --issue=$A --base=feat --base-pr=$Q --pr=$P --branch=mine --worktree=/w/mine
  has "Stack your branch on feat of $Q, which resolves your blocker and is approved but not merged: open your PR against that branch."
  has "Continue $P, which is already open for this work, on its branch mine. Its worktree from a predecessor is at /w/mine; continue there."
}

@test "author: sibling drafts to continue, each with its own branch and worktree" {
  prompt author --issue=$A --pr=$P --branch=b --pr=$Q --branch=c --worktree=/w
  has "Continue $P, which is already open for this work, on its branch b."
  has "Continue $Q, which is already open for this work, on its branch c. Its worktree from a predecessor is at /w; continue there."
}

@test "author: a dead author's parts, each alone and together, with no PR yet" {
  prompt author --issue=$A --died
  has "The author before you died mid-task."
  prompt author --issue=$A "--answering=$P#pullrequestreview-1"
  has "The author before you died mid-task. It was answering $P#pullrequestreview-1."
  prompt author --issue=$A --worktree=/w "--unpushed=abc fix" "--answering=$P#pullrequestreview-1" "--created=issue 9"
  has "The worktree from a predecessor is at /w; continue there."
  has "The author before you died mid-task. It left unpushed commits in its worktree: abc fix. It was answering $P#pullrequestreview-1. It created issue 9, which are yours to clean up."
}

@test "shepherd: one PR, with and without a worktree and an issue" {
  prompt shepherd --pr=$P --branch=b --worktree=/w --issue=$A
  has "Take $P to merge, as its shepherd with the \`dnbg-workflow:shepherd\` skill, and auto-handle any reviewer feedback."
  has "It resolves $A, which is already claimed under your session id."
  has "Its branch is b, and its worktree is at /w; continue there."
  prompt shepherd --pr=$P --branch=b
  has "Its branch is b."
  [[ "$output" != *worktree* && "$output" != *resolves* ]]
}

@test "shepherd: one PR resolving several issues" {
  prompt shepherd --pr=$P --branch=b --issue=$A --issue=$B
  has "It resolves $A, $B, which are already claimed under your session id."
}

@test "shepherd: siblings in the order given, each with its own branch and worktree" {
  prompt shepherd --pr=$Q --branch=b --pr=$P --branch=c --worktree=/w --issue=$A
  has "Take these sibling PRs to merge, in this order, as their shepherd with the \`dnbg-workflow:shepherd\` skill, and auto-handle any reviewer feedback."
  has "They resolve $A, which is already claimed under your session id."
  [[ "$output" == *"- $Q: branch b"$'\n'"- $P: branch c, worktree /w"$'\n'* ]]
}

@test "shepherd: replacing a dead agent takes the died-mid-task parts" {
  prompt shepherd --pr=$P --branch=b --worktree=/w "--unpushed=abc fix" "--answering=$P#pullrequestreview-1" "--created=label x"
  has "The author before you died mid-task. It left unpushed commits in its worktree: abc fix. It was answering $P#pullrequestreview-1. It created label x, which are yours to clean up."
  prompt shepherd --pr=$P --branch=b --worktree=/w --pr=$Q --branch=c --worktree=/x "--unpushed=/w: abc; /x: def"
  has "The author before you died mid-task. It left unpushed commits in its worktrees: /w: abc; /x: def."
}

@test "reviewer: one issue, and a set" {
  prompt reviewer --issue=$A
  [ "${#lines[@]}" -eq 3 ]
  has "Act as the reviewer on $A, in \`reviewer\`'s issue mode."
  prompt reviewer --issue=$A --issue=$B
  [ "${#lines[@]}" -eq 3 ]
  [[ "${lines[1]}" == "Act as the reviewer on $A, $B, one set resolved by one PR, in \`reviewer\`'s issue mode. Post the assignment comment on each issue,"* ]]
}

@test "reviewer: one PR" {
  prompt reviewer --pr=$P
  [ "${#lines[@]}" -eq 3 ]
  has "Review $P, in \`reviewer\`'s PR mode."
}

@test "a call missing a part, or giving one its role or place does not take, is refused" {
  refused "first argument" --issue=$A
  refused "--draft-dir is required" author --issue=$A
  refused "not a flag with a value" author --issue=$A --draft-dir=
  refused "author needs an --issue" author --draft-dir=/d
  refused "needs a --pr" shepherd --issue=$A --draft-dir=/d
  refused "needs its --branch" shepherd --pr=$P --draft-dir=/d
  refused "needs its --branch" author --issue=$A --pr=$P --draft-dir=/d
  refused "after the --issue" author --step=x --issue=$A --draft-dir=/d
  refused "go together" author --issue=$A --base=b --draft-dir=/d
  refused "--unpushed needs" shepherd --pr=$P --branch=b --unpushed=abc --draft-dir=/d
  refused "--unpushed needs" shepherd --pr=$P --branch=b --pr=$Q --branch=c --unpushed=abc --draft-dir=/d
  refused "--issue or --pr, not both" reviewer --issue=$A --pr=$P --draft-dir=/d
  refused "--issue or --pr, not both" reviewer --pr=$P --issue=$A --draft-dir=/d
  refused "one reviewer per PR" reviewer --pr=$P --pr=$Q --draft-dir=/d
  refused "reviewer takes no --branch" reviewer --pr=$P --branch=b --draft-dir=/d
  refused "shepherd takes no --step" shepherd --pr=$P --branch=b --issue=$A --step=x --draft-dir=/d
  refused "URL of its kind" author --issue=$P --draft-dir=/d
  refused "given twice" author --issue=$A --worktree=/a --worktree=/b --draft-dir=/d
  refused "unknown flag" author --issue=$A --stpe=x --draft-dir=/d
}
