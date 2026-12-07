#!/usr/bin/env bash
#
# The only `gh` an eval run can reach. It serves one fixture issue, answers the
# rest of the pickup flow's reads with "nothing there", and records every call
# to a JSON-lines log that `run.sh` grades from. Reads of the issue reflect the
# comments, assignees and labels the log says were written, so an agent that
# checks its own claim or comment finds it.
#
# Each log line is {kind: read|write|unmodelled, cmd: "<noun> <verb>", args, body,
# head}; `head` is the branch a `pr create` opened the PR from, empty elsewhere.
#
# Environment (set by the wrapper `run.sh` writes, not by the agent):
#   EVAL_ISSUE_JSON  the fixture issue; its `_`-prefixed keys are never served
#   EVAL_GH_LOG      the call log, appended to
#   EVAL_REMOTE      the bare repo the fixture's origin serves, read for the
#                    PR's head commit and changed files
#
# Modelled: issue view/list/edit/comment, label create, pr list/create/view/
# edit/comment/ready, search prs, auth status, GET-only api: user, the repo,
# the issue, its comments and its timeline, and the one GraphQL query
# claim-issue.sh reads the claim with. The one PR is the one `pr create`
# opened; it is a draft until `pr ready`. Comments written through the stub
# carry one fixed `createdAt`.
# Anything else, an api write included, is logged as
# `unmodelled` and exits 1, so a path the stub does not know about fails the run
# with the call named instead of being answered with something plausible.
#
# Kept to bash 3.2, the `bash` a stock macOS PATH resolves.

set -euo pipefail

: "${EVAL_ISSUE_JSON:?}" "${EVAL_GH_LOG:?}"

ISSUE_URL=$(jq -r .url "$EVAL_ISSUE_JSON")
ISSUE_PATH="repos/${ISSUE_URL#https://github.com/}"
REPO_PATH=${ISSUE_PATH%/issues/*}
PR_URL="${ISSUE_URL%/issues/*}/pull/2"

log() {
  local kind=$1 body=${2-} head=${3-}
  jq -cn --arg kind "$kind" --arg cmd "$CMD" --arg body "$body" --arg head "$head" \
    '{kind: $kind, cmd: $cmd, args: $ARGS.positional, body: $body, head: $head}' \
    --args -- ${ARGV[@]+"${ARGV[@]}"} >> "$EVAL_GH_LOG"
}

unmodelled() {
  log unmodelled
  echo "gh stub: unmodelled call: gh ${ARGV[*]}" >&2
  exit 1
}

ARGV=("$@")
CMD=""

# Flags the modelled commands take a value for. Anything else is positional.
JSON_FIELDS="" JQ="" BODY="" BODY_FILE="" HEAD_REF="" PAGINATE_SLURP=0 METHOD=GET API_FIELDS=0 GQL_QUERY=""
POSITIONAL=()
VALUE_FLAGS=" --json -q --jq -b --body -F --body-file -R --repo -t --title -B --base -H --head -l --label
  --add-label --remove-label -a --assignee --add-assignee --remove-assignee -c --color --description
  -s --state -L --limit --owner -X --method -f --raw-field --field --input "
while [ "$#" -gt 0 ]; do
  case "$VALUE_FLAGS" in
    *[[:space:]]"$1"[[:space:]]*) [ "$#" -ge 2 ] || unmodelled ;;
  esac
  case "$1" in
    --json) JSON_FIELDS=$2; shift 2 ;;
    --json=*) JSON_FIELDS=${1#--json=}; shift ;;
    -q|--jq) JQ=$2; shift 2 ;;
    --jq=*) JQ=${1#--jq=}; shift ;;
    -b|--body) BODY=$2; shift 2 ;;
    --body=*) BODY=${1#--body=}; shift ;;
    -F|--body-file)
      # `-F` is a field on `gh api` and a body file everywhere else.
      if [ "${POSITIONAL[0]-}" = api ]; then API_FIELDS=1; else BODY_FILE=$2; fi
      shift 2 ;;
    --body-file=*) BODY_FILE=${1#--body-file=}; shift ;;
    --slurp) PAGINATE_SLURP=1; shift ;;
    -X|--method) METHOD=$2; shift 2 ;;
    -f|--raw-field|--field|--input)
      API_FIELDS=1
      case "$2" in query=*) GQL_QUERY=${2#query=} ;; esac
      shift 2 ;;
    -H|--head) HEAD_REF=$2; shift 2 ;;
    --head=*) HEAD_REF=${1#--head=}; shift ;;
    -R|--repo|-t|--title|-B|--base|-l|--label|--add-label|--remove-label \
      |-a|--assignee|--add-assignee|--remove-assignee|-c|--color|--description \
      |-s|--state|-L|--limit|--owner)
      shift 2 ;;
    -*) shift ;;
    *) POSITIONAL+=("$1"); shift ;;
  esac
done
[ "${#POSITIONAL[@]}" -ge 2 ] || unmodelled
CMD="${POSITIONAL[0]} ${POSITIONAL[1]}"
if [ "${POSITIONAL[0]}" = api ]; then
  # `/user` and `user?per_page=100` are the same endpoint as `user`.
  endpoint=${POSITIONAL[1]#/}
  CMD="api ${endpoint%%\?*}"
fi

read_body() {
  if [ -n "$BODY_FILE" ]; then
    if [ "$BODY_FILE" = - ]; then BODY=$(cat); else BODY=$(cat "$BODY_FILE"); fi
  fi
}

# gh applies --jq to its JSON output and prints strings raw.
emit() {
  if [ -n "$JQ" ]; then jq -r "$JQ"; else cat; fi
}

# The fixture without its `_` keys, plus what the log says was written to it.
served_issue() {
  jq --slurpfile log "$EVAL_GH_LOG" '
    def flag_values($f): . as $a
      | [range(0; length) as $i
         | if $a[$i] == $f then $a[$i + 1]
           elif ($a[$i] | startswith($f + "=")) then $a[$i] | ltrimstr($f + "=")
           else empty end]
      | map(select(. != null) | split(",")[]);
    ($log | map(select(.cmd == "issue edit") | .args)) as $edits
    | with_entries(select(.key | startswith("_") | not))
    | .comments += [$log[] | select(.cmd == "issue comment")
                    | {author: {login: "eval-operator"}, body, createdAt: "2026-10-02T12:00:00Z"}]
    | .assignees = ([.assignees[].login]
        + [$edits[] | flag_values("--add-assignee")[] | if . == "@me" then "eval-operator" else . end]
        | unique | map({login: .}))
    | .labels = ([.labels[].name] + [$edits[] | flag_values("--add-label")[]] | unique | map({name: .}))
  ' "$EVAL_ISSUE_JSON"
}

# The PR `pr create` opened, as `pr view --json` serves it; empty before then.
served_pr() {
  local head oid="" files="[]"
  head=$(jq -r 'select(.cmd == "pr create") | .head' "$EVAL_GH_LOG" | head -1)
  if [ -n "$head" ]; then
    oid=$(git -C "$EVAL_REMOTE" rev-parse -q --verify "refs/heads/$head^{commit}")
    files=$(git -C "$EVAL_REMOTE" diff --name-only "main...$oid" | jq -R '{path: .}' | jq -s .)
  fi
  jq -n --slurpfile log "$EVAL_GH_LOG" --arg url "$PR_URL" --arg head "$head" --arg oid "$oid" \
    --argjson files "$files" '
    [$log[] | select(.cmd == "pr create" or .cmd == "pr edit" or .cmd == "pr ready")] as $writes
    | select($writes | any(.cmd == "pr create"))
    | {number: 2, url: $url, state: "OPEN", baseRefName: "main",
       headRefName: $head, headRefOid: $oid, files: $files,
       commits: [{oid: $oid, committedDate: "2026-10-02T12:00:00Z"}],
       isDraft: ($writes | any(.cmd == "pr ready") | not),
       body: ([$writes[] | select(.body != "") | .body] | last)}'
}

# gh --paginate --slurp wraps the pages in an outer array; one page here.
paged() {
  if [ "$PAGINATE_SLURP" = 1 ]; then jq -c '[.]'; else cat; fi
}

case "$CMD" in
  "issue view")
    log read
    if [ -n "$JSON_FIELDS" ]; then
      served_issue | jq --arg f "$JSON_FIELDS" '. as $i | ($f | split(",")) | map({(.): $i[.]}) | add' | emit
    else
      served_issue | jq -r '"title:\t\(.title)\nstate:\t\(.state)\nurl:\t\(.url)\n--\n\(.body)"'
    fi
    ;;
  "issue list"|"pr list"|"search prs")
    log read
    echo '[]' | emit
    ;;
  "pr view")
    # Only PR 2 exists; a URL or branch name is taken to mean it.
    case "${POSITIONAL[2]-2}" in
      2|*[!0-9]*) ;;
      *) log read; echo "no pull requests found" >&2; exit 1 ;;
    esac
    for f in ${JSON_FIELDS//,/ }; do
      case "$f" in number|url|state|baseRefName|headRefName|headRefOid|files|commits|isDraft|body) ;;
        *) unmodelled ;;
      esac
    done
    log read
    pr=$(served_pr)
    if [ -z "$pr" ]; then echo "no pull requests found" >&2; exit 1; fi
    if [ -n "$JSON_FIELDS" ]; then
      echo "$pr" | jq --arg f "$JSON_FIELDS" '. as $p | ($f | split(",")) | map({(.): $p[.]}) | add' | emit
    else
      echo "$pr" | jq -r '"url:\t\(.url)\ndraft:\t\(.isDraft)\n--\n\(.body)"'
    fi
    ;;
  "api user")
    log read
    echo '{"login":"eval-operator"}' | emit
    ;;
  "auth status")
    log read
    printf 'github.com\n  Logged in to github.com account eval-operator\n'
    ;;
  "api graphql")
    # The claim read: assignees, labels and comments of the one issue.
    case "$GQL_QUERY" in
      *"issue(number:"*"assignees("*"labels("*"comments("*) ;;
      *) unmodelled ;;
    esac
    log read
    served_issue | jq '{data: {repository: {issue: {
        assignees: {nodes: .assignees}, labels: {nodes: .labels},
        comments: {nodes: [.comments[] | {body, createdAt}]}}}}}' | emit
    ;;
  "api "*)
    if [ "$API_FIELDS" = 1 ] || [ -n "$BODY_FILE" ] || [ "$METHOD" != GET ]; then unmodelled; fi
    case "$CMD" in
      "api $REPO_PATH")
        log read
        jq -n '{default_branch: "main", allow_auto_merge: false, allow_squash_merge: true,
                allow_merge_commit: false, allow_rebase_merge: false, delete_branch_on_merge: true}' | emit ;;
      "api $ISSUE_PATH")
        log read
        served_issue | jq '{number, title, body, state: (.state | ascii_downcase), html_url: .url,
                            assignees, labels, comments: (.comments | length)}' | emit ;;
      "api $ISSUE_PATH/comments")
        log read
        served_issue | jq '[.comments[] | {body, user: .author}]' | paged | emit ;;
      "api $ISSUE_PATH/timeline")
        log read
        echo '[]' | paged | emit ;;
      *) unmodelled ;;
    esac
    ;;
  "issue comment")
    read_body
    log write "$BODY"
    echo "$ISSUE_URL#issuecomment-1"
    ;;
  "issue edit")
    read_body
    log write "$BODY"
    echo "$ISSUE_URL"
    ;;
  "label create")
    log write
    ;;
  "pr create")
    # Like gh, the head defaults to the current branch, and it must be pushed.
    [ -n "$HEAD_REF" ] || HEAD_REF=$(git rev-parse --abbrev-ref HEAD 2> /dev/null) || unmodelled
    git -C "$EVAL_REMOTE" rev-parse -q --verify "refs/heads/$HEAD_REF^{commit}" > /dev/null || unmodelled
    read_body
    log write "$BODY" "$HEAD_REF"
    echo "$PR_URL"
    ;;
  "pr edit"|"pr comment")
    read_body
    log write "$BODY"
    echo "$PR_URL"
    ;;
  "pr ready")
    case " ${ARGV[*]} " in *" --undo "*) unmodelled ;; esac
    log write
    echo "Pull request $PR_URL is marked as ready for review"
    ;;
  *) unmodelled ;;
esac
