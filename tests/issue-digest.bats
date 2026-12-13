#!/usr/bin/env bats
#
# Tests for the issue digest. `gh` is stubbed and answers every GraphQL read
# from one thread, shaped for whichever script asks, so the digest,
# `claim-issue.sh` and `ready-set.sh` can be checked against each other. The
# scripts run from a copy beside a stub `as-role.sh` that names the operator.

SCRIPTS="${BATS_TEST_DIRNAME}/../dnbg-workflow/scripts"
U=https://github.com/o/r/issues/7
BOT=rev-bot
OP=operator

load live-hooks

setup() {
  STUB="$BATS_TEST_TMPDIR/bin"; mkdir -p "$STUB"
  export THREAD="$BATS_TEST_TMPDIR/thread.json"
  cat > "$STUB/gh" <<'EOF'
#!/usr/bin/env bash
# The query is the argument after `query=`.
for a in "$@"; do case "$a" in query=*) q="$a" ;; esac; done
case "$q" in
  *subIssues*)
    jq -c '{data: {repository: {issue: {url: "https://github.com/o/r/issues/7", number: 7,
      lastEditedAt: null, oldest: {nodes: .}, newest: {totalCount: length, nodes: .},
      subIssues: {totalCount: 0, nodes: []}}}}}' "$THREAD" ;;
  *assignees*)
    jq -c '{data: {repository: {issue: {assignees: {nodes: [{login: "operator"}]},
      labels: {nodes: [{name: "assigned:agent-session"}]}, comments: {nodes: .}}}}}' "$THREAD" ;;
  *)
    jq -c '{data: {repository: {issue: {comments: {
      pageInfo: {hasNextPage: false, endCursor: null}, nodes: .}}}}}' "$THREAD" ;;
esac
EOF
  chmod +x "$STUB/gh"
  export PATH="$STUB:$PATH"
  export CLAUDE_CODE_SESSION_ID=c7f40c25-0000-0000-0000-000000000000
  # The hooks ran for the call, so the entry scripts' liveness check passes.
  live_hooks_setup "$CLAUDE_CODE_SESSION_ID"

  D="$BATS_TEST_TMPDIR/scripts"; mkdir -p "$D"
  cp "$SCRIPTS/issue-digest.sh" "$SCRIPTS/claim-issue.sh" "$SCRIPTS/ready-set.sh" \
     "$SCRIPTS/lib-role.sh" "$SCRIPTS/lib-review.jq" "$SCRIPTS/lib-harness.sh" \
     "$SCRIPTS/lib-usage.sh" "$D/"
  cp -R "$SCRIPTS/harness" "$D/"
  printf '#!/usr/bin/env bash\necho "result=OK login=%s fallback=none"\n' "$OP" > "$D/as-role.sh"
  chmod +x "$D"/*.sh
  DIGEST="$D/issue-digest.sh"
}

# One comment, numbered by its minute so its URL and time are predictable:
# <minute> <login> <body> [minimized]
c() {
  jq -cn --argjson m "$1" --arg l "$2" --arg b "$3" --arg u "$U" --argjson z "${4:-false}" '
    { author: {login: $l}, body: $b, isMinimized: $z,
      createdAt: "2026-01-01T00:\($m | tostring | if length < 2 then "0" + . else . end):00Z",
      url: "\($u)#issuecomment-\($m)" }'
}
thread() { printf '%s\n' "$@" | jq -cs . > "$THREAD"; }

# Every kind the digest classifies, plus ones it does not. Each body carries
# SECRET past its first line, which must never reach the output.
full_thread() {
  local tail=$'\n\nSECRET body text.'
  thread \
    "$(c 1 author 'Claimed by an agent session (0badc0de).')" \
    "$(c 2 "$BOT" "**Spec review, round 1: CHANGES REQUESTED**$tail")" \
    "$(c 3 author "Round 1 response.$tail" true)" \
    "$(c 4 "$BOT" "**Spec review, round 2: READY**$tail")" \
    "$(c 5 author 'Released by an agent session (0badc0de).')" \
    "$(c 6 author 'Claimed by an agent session (c7f40c25).')" \
    "$(c 7 "$BOT" 'Claude Code is acting as reviewer on this issue.')" \
    "$(c 8 author "Delegated question: which base?$tail")" \
    "$(c 9 author "Delegated question: which name?$tail")" \
    "$(c 10 "$OP" "Use main.$tail")" \
    "$(c 11 orch "Decision log: 7-D1 — proposed

**Question:** ${U}#issuecomment-8
**Answer:** Base on main.
**Basis:** SECRET basis.")" \
    "$(c 12 orch "Decision log: 7-D1 — decided

**Question:** ${U}#issuecomment-8
**Answer:** Base on main, per the operator.
**Basis:** SECRET basis.")" \
    "$(c 13 orch "Decision log: archived rows$tail")" \
    "$(c 14 "$BOT" "**Project review, round 1: ACCEPTED**$tail")" \
    "$(c 15 author $'Usage:\n\n```\nSECRET usage\n```')" \
    "$(c 16 "$OP" "Also rename it.$tail")"
}

@test "a thread of every kind digests to one line per item, and no body" {
  full_thread
  run "$DIGEST" o/r 7
  [ "$status" -eq 0 ]
  local expected
  expected=$(cat <<EOF
claim state=OWN claim=c7f40c25 at=2026-01-01T00:06:00Z assignees=operator labels=assigned:agent-session url=${U}#issuecomment-6
row 2026-01-01T00:11:00Z ${U}#issuecomment-11 Decision log: 7-D1 — proposed · **Answer:** Base on main.
row 2026-01-01T00:12:00Z ${U}#issuecomment-12 Decision log: 7-D1 — decided · **Answer:** Base on main, per the operator.
row 2026-01-01T00:13:00Z ${U}#issuecomment-13 Decision log: archived rows
question 2026-01-01T00:09:00Z ${U}#issuecomment-9 Delegated question: which name?
verdict 2026-01-01T00:04:00Z ${U}#issuecomment-4 rev-bot **Spec review, round 2: READY**
verdict 2026-01-01T00:14:00Z ${U}#issuecomment-14 rev-bot **Project review, round 1: ACCEPTED**
operator 2026-01-01T00:16:00Z ${U}#issuecomment-16
other 2026-01-01T00:07:00Z ${U}#issuecomment-7 rev-bot Claude Code is acting as reviewer on this issue.
other 2026-01-01T00:10:00Z ${U}#issuecomment-10 operator Use main.
skipped minimized=1 usage=1 superseded=1 claims=2
EOF
)
  [ "$(sed '$d' <<<"$output")" = "$expected" ]
  [[ "${lines[${#lines[@]}-1]}" =~ ^result=OK\ now=[0-9T:Z-]+\ comments=16\ operator=operator$ ]]
  [[ "$output" != *SECRET* ]]
}

@test "the claim agrees with claim-issue.sh on the same thread" {
  full_thread
  run "$D/claim-issue.sh" o/r 7
  local want="claim state=${output#result=}"
  run "$DIGEST" o/r 7
  [ "${lines[0]%% url=*}" = "$want" ]
}

@test "the latest spec or set verdict agrees with ready-set.sh on the same thread" {
  full_thread
  run "$D/ready-set.sh" o/r 7 --slug="$BOT"
  local url verdict
  url=$(head -1 <<<"$output" | jq -r .parent.verdict_url)
  verdict=$(head -1 <<<"$output" | jq -r .parent.verdict)
  run "$DIGEST" o/r 7
  local line; line=$(grep -E '^verdict .* \*\*(Spec|Set) review' <<<"$output" | tail -1)
  [[ "$line" == "verdict "*" $url $BOT **"*": $verdict**" ]]
}

@test "a handover is a claims comment, and the claim line carries handed_over" {
  thread "$(c 1 author 'Claimed by an agent session (0badc0de).')" \
         "$(c 2 author 'Handed over by an agent session (0badc0de).')"
  run "$DIGEST" o/r 7
  [ "${lines[0]}" = "claim state=FOREIGN claim=0badc0de at=2026-01-01T00:01:00Z handed_over=1 assignees=operator labels=assigned:agent-session url=${U}#issuecomment-1" ]
  [ "${lines[1]}" = "skipped minimized=0 usage=0 superseded=0 claims=1" ]
}

@test "an issue with no comments digests to its claim, the counts and the result" {
  thread
  run "$DIGEST" o/r 7
  [ "${#lines[@]}" -eq 3 ]
  [ "${lines[1]}" = "skipped minimized=0 usage=0 superseded=0 claims=0" ]
  [[ "${lines[2]}" == result=OK*" comments=0 operator=operator" ]]
}

@test "a question stays open when a row links only a longer URL it prefixes" {
  thread "$(c 1 author 'Delegated question: which base?')" \
         "$(c 2 orch "Decision log: 7-D1 — decided

**Question:** ${U}#issuecomment-10
**Answer:** Main.")"
  run "$DIGEST" o/r 7
  [[ "$output" == *"question 2026-01-01T00:01:00Z ${U}#issuecomment-1 Delegated question: which base?"* ]]
}

@test "a minimized question or verdict is withdrawn: counted, never a line" {
  thread "$(c 1 author 'Delegated question: which base?' true)" \
         "$(c 2 "$BOT" '**Spec review, round 1: READY**')" \
         "$(c 3 "$BOT" '**Spec review, round 2: CHANGES REQUESTED**' true)"
  run "$DIGEST" o/r 7
  [[ "$output" != *"question "* ]]
  [ "$(grep '^verdict ' <<<"$output")" = "verdict 2026-01-01T00:02:00Z ${U}#issuecomment-2 rev-bot **Spec review, round 1: READY**" ]
  [[ "$output" == *"minimized=2 "* ]]
}

@test "an operator comment in the same second as the last row, but after it, is open" {
  thread "$(c 1 orch 'Decision log: 7-D1 — decided')" "$(c 1 "$OP" 'Also rename it.')"
  jq -c '.[1].url += "b"' "$THREAD" > "$THREAD.t" && mv "$THREAD.t" "$THREAD"
  run "$DIGEST" o/r 7
  [[ "$output" == *"operator 2026-01-01T00:01:00Z ${U}#issuecomment-1b"* ]]
}

@test "the claim line points at the comment carrying the reported id, not one in the same second" {
  thread "$(c 1 author 'Claimed by an agent session (c7f40c25).')" \
         "$(c 1 author 'Claimed by an agent session (0badc0de).')"
  jq -c '.[1].url += "b" | .[0].url += "a"' "$THREAD" > "$THREAD.t" && mv "$THREAD.t" "$THREAD"
  printf '#!/usr/bin/env bash\necho "result=OWN claim=c7f40c25 at=2026-01-01T00:01:00Z assignees=operator labels=assigned:agent-session"\n' > "$D/claim-issue.sh"
  run "$DIGEST" o/r 7
  [[ "${lines[0]}" == *" url=${U}#issuecomment-1a" ]]
  [[ "$output" == *"claims=1"* ]]
}

@test "a verdict's first line is cut at 160" {
  local long; long=$(printf 'x%.0s' {1..200})
  thread "$(c 1 "$BOT" "**Spec review, round 1: READY** $long")"
  run "$DIGEST" o/r 7
  local line; line=$(grep '^verdict ' <<<"$output")
  [[ "$line" == *"$(printf 'x%.0s' {1..127})" ]]
  [[ "$line" != *"$long"* ]]
}

@test "a minimized latest verdict is withdrawn for ready-set.sh too, so the two still agree" {
  thread "$(c 1 "$BOT" '**Spec review, round 1: READY**')" \
         "$(c 2 "$BOT" '**Spec review, round 2: CHANGES REQUESTED**' true)"
  run "$D/ready-set.sh" o/r 7 --slug="$BOT"
  [ "$(head -1 <<<"$output" | jq -r .parent.verdict_url)" = "${U}#issuecomment-1" ]
  run "$DIGEST" o/r 7
  [ "$(grep '^verdict ' <<<"$output")" = "verdict 2026-01-01T00:01:00Z ${U}#issuecomment-1 rev-bot **Spec review, round 1: READY**" ]
}

@test "a bot login loses its [bot] suffix, so its rounds are one author's" {
  thread "$(c 1 "$BOT[bot]" '**Set review, round 1: CHANGES REQUESTED**')" \
         "$(c 2 "$BOT" '**Set review, round 2: READY**')"
  run "$DIGEST" o/r 7
  [ "$(grep -c '^verdict ' <<<"$output")" -eq 1 ]
  [[ "$output" == *"superseded=1"* ]]
}

@test "with no row, every unclassified operator comment is an operator line" {
  thread "$(c 1 "$OP" 'First.')" "$(c 2 someone 'Second.')"
  run "$DIGEST" o/r 7
  [[ "$output" == *"operator 2026-01-01T00:01:00Z ${U}#issuecomment-1"* ]]
  [[ "$output" == *"other 2026-01-01T00:02:00Z ${U}#issuecomment-2 someone Second."* ]]
}

@test "first lines are cut: rows and questions at 160, other comments at 80" {
  local long; long=$(printf 'x%.0s' {1..200})
  thread "$(c 1 orch "Decision log: $long")" "$(c 2 someone "$long")"
  run "$DIGEST" o/r 7
  local row other
  row=$(grep '^row ' <<<"$output"); other=$(grep '^other ' <<<"$output")
  [ "${row##* }" = "$(printf 'x%.0s' {1..146})" ]
  [ "${other##* }" = "$(printf 'x%.0s' {1..80})" ]
}

@test "the thread is read page by page" {
  cat > "$STUB/gh" <<'EOF'
#!/usr/bin/env bash
for a in "$@"; do case "$a" in query=*) q="$a" ;; cursor=*) cur="$a" ;; esac; done
case "$q" in
  *assignees*) echo '{"data":{"repository":{"issue":{"assignees":{"nodes":[]},"labels":{"nodes":[]},"comments":{"nodes":[]}}}}}' ;;
  *) if [ -z "${cur:-}" ]; then
       echo '{"data":{"repository":{"issue":{"comments":{"pageInfo":{"hasNextPage":true,"endCursor":"p2"},"nodes":[{"author":{"login":"a"},"body":"one","createdAt":"2026-01-01T00:01:00Z","url":"u1","isMinimized":false}]}}}}}'
     else
       echo '{"data":{"repository":{"issue":{"comments":{"pageInfo":{"hasNextPage":false,"endCursor":null},"nodes":[{"author":{"login":"a"},"body":"two","createdAt":"2026-01-01T00:02:00Z","url":"u2","isMinimized":false}]}}}}}'
     fi ;;
esac
EOF
  run "$DIGEST" o/r 7
  [[ "$output" == *"other 2026-01-01T00:01:00Z u1 a one"* ]]
  [[ "$output" == *"other 2026-01-01T00:02:00Z u2 a two"* ]]
  [[ "$output" == *"comments=2 "* ]]
}

@test "an issue that does not resolve is not-found" {
  printf '#!/usr/bin/env bash\necho %s\nexit 1\n' \
    "'{\"data\":{\"repository\":{\"issue\":null}},\"errors\":[{\"type\":\"NOT_FOUND\"}]}'" > "$STUB/gh"
  run "$DIGEST" o/r 7
  [[ "$output" =~ ^result=ERROR\ reason=not-found\  ]]
}

@test "a claim that cannot be read fails the digest, named for claim-issue.sh's reason" {
  thread
  printf '#!/usr/bin/env bash\necho "result=ERROR reason=issue-query now=x"\n' > "$D/claim-issue.sh"
  run "$DIGEST" o/r 7
  [[ "$output" =~ ^result=ERROR\ reason=claim-issue-query\  ]]
  [ "${#lines[@]}" -eq 1 ]
}

@test "an operator that cannot be read fails the digest" {
  thread
  printf '#!/usr/bin/env bash\necho "result=ERROR reason=operator-auth"\nexit 0\n' > "$D/as-role.sh"
  run "$DIGEST" o/r 7
  [[ "$output" =~ ^result=ERROR\ reason=operator\  ]]
}

@test "bad arguments and another forge are refused before any read" {
  printf '#!/usr/bin/env bash\nexit 99\n' > "$STUB/gh"
  run "$DIGEST" o/r
  [[ "$output" =~ ^result=ERROR\ reason=bad-args\  ]]
  run "$DIGEST" o 7
  [[ "$output" =~ ^result=ERROR\ reason=bad-args\  ]]
  FORGE=gitlab run "$DIGEST" o/r 7
  [[ "$output" =~ ^result=ERROR\ reason=unsupported-forge\  ]]
}
