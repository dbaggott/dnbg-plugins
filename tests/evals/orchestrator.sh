#!/usr/bin/env bash
# Sourced by the evals that run live orchestrators against REPO. They set REPO,
# SCRIPTS (the tree's dnbg-workflow/scripts), TREE (the tree's root) and CLAUDE
# (the claude binary), and optionally MODEL and MAX_BUDGET_USD.

# <pid> -> stops it and everything under it. Each process is stopped before its
# children are listed, so none can spawn a process the kill misses, and is
# killed after them.
kill_tree() {
  local child
  kill -STOP "$1" 2> /dev/null || return 0
  for child in $(pgrep -P "$1" || true); do kill_tree "$child"; done
  kill -KILL "$1" 2> /dev/null || true
}

# <pid> -> kills an orchestrator started by start_orchestrator, and reaps it so
# the shell does not print a job notice for the kill
stop_orchestrator() {
  kill_tree "$1"
  wait "$1" 2> /dev/null || true
}

body_of() { gh issue view "$1" --repo "$REPO" --json body --jq .body; }

# <issue-url> -> claim-issue.sh's read of it as a session holding nothing. With
# a session id it would first check that hooks ran for this shell's command,
# which no eval script's command has, so the id is left unset.
claim_line() {
  env -u CLAUDE_CODE_SESSION_ID DNBG_HARNESS=claude \
    "$SCRIPTS/claim-issue.sh" "$REPO" "${1##*/}" 2> /dev/null | tail -1
}

# <issue-url> <session-uuid> -> whether that session holds the latest claim:
# OWN, FOREIGN, UNCLAIMED or ERROR, as claim-issue.sh would read it as that
# session
claim_of() {
  local line verdict
  line=$(claim_line "$1") || true
  line=${line#result=}
  verdict=${line%% *}
  if [ "$verdict" = FOREIGN ] && [[ " $line " == *" claim=${2:0:8} "* ]]; then
    verdict=OWN
  fi
  echo "$verdict"
}

# <url-file> <title> <body-file> -> files the issue, records its URL in
# <url-file>, and prints it
file_issue() {
  local url
  url=$(gh issue create --repo "$REPO" --title "$2" --body-file "$3" | tail -1) || return 1
  case "$url" in https://*/issues/[0-9]*) ;; *) return 1 ;; esac
  echo "$url" | tee "$1"
}

# <run-dir> <name> <session-uuid> <prompt> -> clones REPO to <run-dir>/<name>,
# starts an orchestrator there in the background, and sets ORCH_PID to its pid.
# Not called in a command substitution, so the orchestrator stays this shell's
# child.
start_orchestrator() {
  local dir=$1 name=$2
  ORCH_PID=""
  gh repo clone "$REPO" "$dir/$name" -- -q 2> /dev/null || return 1
  (
    cd "$dir/$name" || exit 1
    exec env -u CLAUDE_CODE_SESSION_ID "$CLAUDE" -p --session-id "$3" \
      --output-format stream-json --verbose --setting-sources "" \
      --plugin-dir "$TREE/dnbg-workflow" --permission-mode bypassPermissions \
      ${MODEL:+--model "$MODEL"} ${MAX_BUDGET_USD:+--max-budget-usd "$MAX_BUDGET_USD"} \
      <<< "$4" > "$dir/$name.jsonl" 2> "$dir/$name.stderr"
  ) &
  ORCH_PID=$!
  echo "$ORCH_PID" > "$dir/$name.pid"
}

# <iso> <seconds> -> the UTC time that many seconds before <iso>, as an iso
iso_before() {
  local t
  t=$(TZ=UTC date -j -f %Y-%m-%dT%H:%M:%SZ "$1" +%s 2> /dev/null || date -u -d "$1" +%s)
  t=$(( t - $2 ))
  date -u -r "$t" +%Y-%m-%dT%H:%M:%SZ 2> /dev/null || date -u -d "@$t" +%Y-%m-%dT%H:%M:%SZ
}

# <deadline> -> 0 while it is still ahead
before() { [ "$(date +%s)" -lt "$1" ]; }

# <run-dir> <label> <name>... -> closes the open PRs of each issue whose URL is
# in <run-dir>/<name>, deleting their branches, then the issue itself
close_run() {
  local dir=$1 label=$2 f url pr; shift 2
  for f in "$@"; do
    [ -s "$dir/$f" ] || continue
    url=$(cat "$dir/$f")
    for pr in $("$SCRIPTS/pr-sources.sh" "$REPO" "${url##*/}" 2> /dev/null | awk '/^https:/ && / state=(OPEN|unknown)$/ { print $1 }'); do
      gh pr close "$pr" --delete-branch --comment "Closed by the $label at the end of its run." > /dev/null 2>&1 || true
    done
    gh issue close "$url" --repo "$REPO" --reason "not planned" \
      --comment "Closed by the $label at the end of its run." > /dev/null 2>&1 || true
  done
}
