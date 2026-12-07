#!/usr/bin/env bats
#
# Tests for the review post. The role tree and the App API are tests/role-tree's;
# `gh` is stubbed here. The PR's reviews are a JSON file the POST appends to, and
# POST_MODE says what the POST does and what its caller sees:
#   ok | wrong-login | 502-landed | 502-late | 502-lost | dropped-landed |
#   garbled-landed | bad-line | bad-path | 422 | 403
# The 422 bodies are GitHub's own, captured from a live POST.

bats_require_minimum_version 1.5.0

load trace-dir
load clock
load role-tree
load reap

SHA=1111111111111111111111111111111111111111
OLD=2222222222222222222222222222222222222222
AT=2026-08-01T00:00:00Z

setup() {
  contain_traces
  make_role_tree
  stub_forge
  configure_role reviewer 1 rev
  setup_clock
  POST="$TREE/scripts/post-review.sh"
  D="$BATS_TEST_TMPDIR/it's drafts"; mkdir -p "$D"
  printf "It's wrong:\n\n\`\$(x)\` \"quoted\"\n" > "$D/review.md"
  printf "Don't.\nSecond line\n" > "$D/inline-1.md"
  jq -n --arg f "$D/inline-1.md" \
    '[{path: "a.sh", line: 4, body_file: $f}, {path: "b.sh", line: 2, side: "LEFT", body_file: $f}]' > "$D/inline.json"
  export REVIEWS="$BATS_TEST_TMPDIR/reviews.json"; echo '[]' > "$REVIEWS"
  export SENT="$BATS_TEST_TMPDIR/sent.json" LISTS="$BATS_TEST_TMPDIR/lists"; : > "$LISTS"
  export FAIL="$BATS_TEST_TMPDIR/fail"; : > "$FAIL"   # head, list or relist
  export HEAD_SHA=$SHA POST_MODE=ok AT
  cat > "$STUB/gh" <<'STUB_EOF'
#!/usr/bin/env bash
land() {  # <login>
  jq --slurpfile p "$SENT" --arg login "$1" --arg at "$AT" '. + [$p[0] | {
      id: 900, html_url: "https://github.com/acme/r/pull/7#pullrequestreview-900",
      state: {APPROVE: "APPROVED", REQUEST_CHANGES: "CHANGES_REQUESTED"}[.event],
      commit_id, body, submitted_at: $at, user: {login: $login}}]' "$REVIEWS" > "$REVIEWS.new"
  mv "$REVIEWS.new" "$REVIEWS"
}
refuse() {  # <status> <error>
  printf '{"message":"Unprocessable Entity","errors":["%s"],"status":"%s"}' "$2" "$1"
  echo "gh: Unprocessable Entity (HTTP $1)" >&2; exit 1
}
case "$*" in
  "pr view 7 --repo acme/r --json headRefOid "*)
    ! grep -qx head "$FAIL" || exit 1
    echo "$HEAD_SHA" ;;
  "api --paginate repos/acme/r/pulls/7/reviews?per_page=100")
    echo list >> "$LISTS"
    ! grep -qx list "$FAIL" || exit 1
    if grep -qx relist "$FAIL" && [ -f "$SENT" ]; then exit 1; fi
    if [ "$POST_MODE" = 502-late ] && [ "$(wc -l < "$LISTS")" -eq 4 ]; then land 'rev[bot]'; fi
    # One array per page, as gh prints them.
    jq '.[:1], .[1:]' "$REVIEWS" ;;
  "api repos/acme/r/pulls/7/reviews --input -")
    [ "$GH_TOKEN" = "$STUB_TOKEN" ] || { echo "not the bot's token" >&2; exit 1; }
    cat > "$SENT"
    case "$POST_MODE" in
      ok)             land 'rev[bot]'; jq '.[-1]' "$REVIEWS" ;;
      wrong-login)    land operator-login; jq '.[-1]' "$REVIEWS" ;;
      502-landed)     land 'rev[bot]'; echo "gh: Server Error (HTTP 502)" >&2; exit 1 ;;
      502-late|502-lost) echo "gh: Server Error (HTTP 502)" >&2; exit 1 ;;
      dropped-landed) land 'rev[bot]'; echo 'Post "https://api.github.com/…": EOF' >&2; exit 1 ;;
      garbled-landed) land 'rev[bot]'; echo '{"id": 9' ;;
      bad-line)       refuse 422 "Line could not be resolved" ;;
      bad-path)       refuse 422 "Path could not be resolved" ;;
      422)            refuse 422 "The commitOID is not part of the pull request" ;;
      403)            refuse 403 "Resource not accessible by integration" ;;
    esac ;;
  *) echo "unexpected: gh $*" >&2; exit 1 ;;
esac
STUB_EOF
}

post() {  # [<event>] [<flags>…]
  local event=${1:-request-changes}; shift || true
  run --separate-stderr "$POST" acme/r 7 --sha="$SHA" --event="$event" --body="$D/review.md" "$@"
  [ "$status" -eq 0 ]
}

ok() {  # <state> <recovered> -> the OK line expected
  echo "result=OK url=https://github.com/acme/r/pull/7#pullrequestreview-900 state=$1 login=rev[bot] submitted_at=$AT recovered=$2"
}

earlier() {  # <id> <state> <sha> [<login>] — a review already on the PR
  jq --argjson id "$1" --arg s "$2" --arg sha "$3" --arg l "${4:-rev[bot]}" \
    '. + [{id: $id, html_url: "u\($id)", state: $s, submitted_at: "2026-07-01T00:00:00Z",
           body: "x\n<!-- reviewed-sha: \($sha) -->\n", user: {login: $l}}]' "$REVIEWS" > "$REVIEWS.new"
  mv "$REVIEWS.new" "$REVIEWS"
}

@test "an approval posts the body as written, pinned and stamped with the SHA" {
  # A path ending in `=` is a value, not an empty flag.
  cp "$D/review.md" "$D/review="
  post approve --body="$D/review="
  [ "$output" = "$(ok APPROVED 0)" ]
  jq -e --rawfile b "$D/review.md" --arg sha "$SHA" \
    '. == {commit_id: $sha, event: "APPROVE", comments: [],
           body: ($b + "\n<!-- reviewed-sha: \($sha) -->\n")}' "$SENT"
}

@test "inline comments keep an apostrophe and a newline, and side defaults to RIGHT" {
  post request-changes --inline="$D/inline.json" --stamp=2026.12.6
  [ "$output" = "$(ok CHANGES_REQUESTED 0)" ]
  jq -e --rawfile b "$D/review.md" --rawfile c "$D/inline-1.md" --arg sha "$SHA" \
    '. == {commit_id: $sha, event: "REQUEST_CHANGES",
           comments: [{path: "a.sh", line: 4, side: "RIGHT", body: $c},
                      {path: "b.sh", line: 2, side: "LEFT", body: $c}],
           body: ($b + "\n<!-- reviewed-sha: \($sha) -->\n<!-- dnbg-workflow 2026.12.6 -->\n")}' "$SENT"
}

@test "--round-dir prints the first watch call above the result" {
  post approve --round-dir="$D"
  [ "${lines[0]}" = "── arm ──" ]
  [ "${lines[1]}" = "\"$TREE/scripts/watch-pr.sh\" acme/r 7 $SHA $AT rev --role=reviewer --round-dir='${D/\'/\'\\\'\'}' --last-verdict=" ]
  [ "${lines[2]}" = "$(ok APPROVED 0)" ]
}

@test "a slug configured with its [bot] suffix is still the bot's login" {
  DNBG_REVIEWER_SLUG='rev[bot]' post approve
  [ "$output" = "$(ok APPROVED 0)" ]
}

@test "a moved head posts nothing" {
  HEAD_SHA=$OLD
  post approve --round-dir="$D"
  [ "$output" = "result=HEAD_MOVED head=$OLD" ]
  [ ! -f "$SENT" ]
}

@test "a failed read before the post posts nothing" {
  local read
  for read in head list; do
    echo "$read" > "$FAIL"
    post
    [ "$output" = "result=ERROR reason=pr-view" ]
  done
  [ ! -f "$SENT" ]
}

@test "a 5xx, a dropped connection or a garbled answer that landed is recovered" {
  local mode
  for POST_MODE in 502-landed dropped-landed garbled-landed; do
    echo '[]' > "$REVIEWS"
    post request-changes --round-dir="$D"
    [ "${lines[0]}" = "── arm ──" ]
    [ "${lines[2]}" = "$(ok CHANGES_REQUESTED 1)" ] || { echo "$POST_MODE: $output"; false; }
  done
}

@test "a 5xx whose review is listed late is recovered" {
  POST_MODE=502-late
  post
  [ "$output" = "$(ok CHANGES_REQUESTED 1)" ]
}

@test "a 5xx that did not land is posted once, and reports the ids from before" {
  POST_MODE=502-lost
  post
  [ "$output" = "result=ERROR reason=server before=none" ]
  [[ $stderr == *"(HTTP 502)"* ]]
  [ "$(cat "$CLOCK")" -eq 30 ]
  [ "$(jq length "$REVIEWS")" -eq 0 ]
}

@test "an older review by the bot at the same SHA and state is not this one" {
  earlier 5 CHANGES_REQUESTED "$SHA"; earlier 6 COMMENTED "$OLD"; earlier 7 APPROVED "$SHA" someone
  POST_MODE=502-lost
  post
  [ "$output" = "result=ERROR reason=server before=5,6" ]
}

@test "a listing that fails after a 5xx is server, with the ids from before" {
  earlier 5 APPROVED "$OLD"
  POST_MODE=502-landed; echo relist > "$FAIL"
  post
  [ "$output" = "result=ERROR reason=server before=5" ]
}

@test "a review that landed under another login names it, and arms nothing" {
  POST_MODE=wrong-login
  post approve --round-dir="$D"
  [ "$output" = "result=ERROR reason=wrong-login url=https://github.com/acme/r/pull/7#pullrequestreview-900" ]
}

@test "a line or path outside the diff is bad-line, any other 4xx is post, each with GitHub's message" {
  local mode want said
  while read -r mode want said; do
    POST_MODE=$mode
    post request-changes --inline="$D/inline.json"
    [ "$output" = "result=ERROR reason=$want" ] || { echo "$mode: $output"; false; }
    [[ $stderr == *"$said"* ]]
  done <<'CASES'
bad-line bad-line Line could not be resolved
bad-path bad-line Path could not be resolved
422 post The commitOID is not part of the pull request
403 post Resource not accessible by integration
CASES
  # Only the read before each post: a 4xx wrote nothing to look for.
  [ "$(wc -l < "$LISTS")" -eq 4 ]
}

@test "a resolver that refuses, on the login or on the post, is role" {
  printf '#!/usr/bin/env bash\nexit 22\n' > "$STUB/curl"
  post
  [ "$output" = "result=ERROR reason=role" ]
  [[ $stderr == *"as-role.sh: result=ERROR reason=credential"* ]]
  rm -rf "$XDG_CONFIG_HOME"
  post
  [ "$output" = "result=ERROR reason=role" ]
  [[ $stderr == *"as-role.sh: result=ERROR reason=not-configured"* ]]
  [ ! -f "$SENT" ]
}

refused() {  # <args>…
  run --separate-stderr "$POST" "$@"
  [ "$status" -eq 0 ]
  [ "$output" = "result=ERROR reason=bad-args" ] || { echo "$*: $output"; false; }
  [[ $stderr == *"post-review.sh: "* ]]
}

@test "bad arguments reach no forge" {
  local a=(acme/r 7) s="--sha=$SHA" e=--event=request-changes b="--body=$D/review.md" bad
  printf ' \n' > "$D/blank.md"
  refused "${a[@]}" --sha=1111111 "$e" "$b"
  refused "${a[@]}" "$s" --event=comment "$b"
  refused "${a[@]}" "$s" "$e"
  refused "${a[@]}" "$s" "$e" --body="$D/blank.md"
  refused "${a[@]}" "$s" "$e" --body="$D/none.md"
  refused "${a[@]}" "$s" "$e" "$b" --stamp=
  refused "${a[@]}" "$s" "$e" "$b" "--stamp=1 -->"
  refused "${a[@]}" "$s" "$e" "$b" --other
  refused "${a[@]}" 8 "$s" "$e" "$b"
  refused r 7 "$s" "$e" "$b"
  refused acme/r x "$s" "$e" "$b"
  refused "${a[@]}" "$s" --event=approve "$b" --inline="$D/inline.json"
  refused "${a[@]}" "$s" "$e" "$b" --inline="$D/none.json"
  for bad in '{}' 'x' '[] []' '[{"path":"a","line":1}]' "[{\"path\":\"a\",\"line\":1,\"body_file\":\"$D/none.md\"}]" \
             "[{\"path\":\"a\",\"line\":1,\"body_file\":\"$D/blank.md\"}]" \
             "[{\"path\":\"a\",\"line\":0,\"body_file\":\"$D/review.md\"}]" \
             "[{\"path\":\"a\",\"line\":1,\"side\":\"right\",\"body_file\":\"$D/review.md\"}]" \
             "[{\"path\":\"a\",\"line\":3,\"start_line\":1,\"body_file\":\"$D/review.md\"}]"; do
    printf '%s' "$bad" > "$D/bad.json"
    refused "${a[@]}" "$s" "$e" "$b" --inline="$D/bad.json"
  done
  [ ! -s "$LISTS" ]
}

@test "another forge is refused" {
  FORGE=gitlab post
  [ "$output" = "result=ERROR reason=unsupported-forge" ]
}

@test "watch-arm.sh reads the stamp the script writes" {
  post approve --stamp=2026.12.6
  # commit.oid as a force-push leaves it, so only the stamp names SHA.
  export GQL="$BATS_TEST_TMPDIR/gql.json"
  jq --arg old "$OLD" '{data: {repository: {pullRequest: {headRefOid: $old, isDraft: false,
      createdAt: "2026-07-01T00:00:00Z", timelineItems: {nodes: []},
      reviews: {nodes: [.[-1] | {state, body, submittedAt: .submitted_at,
                                 author: {login: "rev"}, commit: {oid: $old}}]}}}}}' "$REVIEWS" > "$GQL"
  printf '#!/usr/bin/env bash\ncat "$GQL"\n' > "$STUB/gh"
  run "$TREE/scripts/watch-arm.sh" acme/r 7 --role=reviewer
  [[ "$output" == *"/watch-pr.sh\" acme/r 7 $SHA $AT rev --role=reviewer"* ]]
}
