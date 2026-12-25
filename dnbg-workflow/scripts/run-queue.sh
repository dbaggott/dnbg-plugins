#!/usr/bin/env bash
# Resolve a list of issues one at a time, each in an agent session of its own.
#
#   run-queue.sh --in <folder> <issue-url>... [--in <folder> <issue-url>...]...
#                -- <agent command> [arg...]
#
# The sessions of the issues after an `--in` start in its folder: a checkout of
# those issues' repo.
#
# GitHub says when an issue is finished; this script only starts the next
# session. An agent going idle means nothing here, since its turn also ends at a
# question and at the merge handoff. For each issue in order:
#
#   closed     skip it, so running the same list again restarts a queue
#   claimed    start nothing, whoever holds it
#   otherwise  start `<agent command> "resolve <issue-url>"` in a Herdr terminal
#              named `<repo>-<number>`. The command ends with what
#              introduces a prompt, such as `--`
#
# then wait for the issue to close, for whatever reason. While it is open with no
# live session of this queue's on it, the terminal that launched the queue gets
# one message about it, and the wait goes on. A message that terminal does not
# take, as while it shows a question, is tried again at each read.
#
# Run it in a Herdr terminal of its own, through run-queue-tab.sh. That terminal's
# parent is where messages go, and its `herdr.space` label is copied to each
# session. The log is stdout, one timestamped line per event. Exits 0 once every
# issue is closed, and 1, with a last line opening `queue stopped:`, when a session
# does not start or an issue cannot be read.
#
# INTERVAL and FAIL_MAX (lib-poll.sh) default to a read a minute and about half an
# hour of failed ones. The library's window does not apply: a queue waits as long
# as its issues take.
#
# ⚠️ THE FORGE IS ASSUMED TO BE GITHUB: the `FORGE` guard
# below refuses any other forge. The Herdr calls are not GitHub-shaped.
set -euo pipefail

INTERVAL=${INTERVAL:-60}
FAIL_MAX=${FAIL_MAX:-30}
HEARTBEAT=${HEARTBEAT:-3600}
HERE="$(cd "$(dirname "$0")" && pwd)"
# shellcheck source=./lib-poll.sh
. "$HERE/lib-poll.sh"

log() { printf '%s %s\n' "$(poll_now_iso)" "$*"; }
fail() { log "queue stopped: $*"; exit 1; }

FORGE="${FORGE:-github}"
[ "$FORGE" = github ] || fail unsupported-forge

URL_SHAPE='^https://github\.com/([A-Za-z0-9-]+/[A-Za-z0-9._-]+)/issues/([0-9]+)$'
URLS=(); DIRS=(); DIR=""
while [ "$#" -gt 0 ] && [ "$1" != -- ]; do
  if [ "$1" = --in ]; then
    DIR=$(cd "${2:-}" 2>/dev/null && [ -n "${2:-}" ] && pwd) || fail "no such folder: --in ${2:-}"
    shift 2; continue
  fi
  [[ "$1" =~ $URL_SHAPE ]] || fail "not a GitHub issue URL: $1"
  [ -n "$DIR" ] || fail "no --in <folder> before $1"
  URLS+=("$1"); DIRS+=("$DIR"); shift
done
[ "${#URLS[@]}" -gt 0 ] || fail "no issues given"
[ "$#" -gt 1 ] || fail "no agent command after --"
shift
AGENT=("$@")

# An `hc` name is at most 32 of a-z 0-9 - _ . and starts with a letter or digit.
session_name() {  # <owner/repo> <n>
  local repo
  repo=$(printf '%s' "${1##*/}" | tr '[:upper:]' '[:lower:]' | sed 's/^[^a-z0-9]*//')
  printf '%s-%s' "${repo:0:$((31 - ${#2}))}" "$2"
}

# One streak across both reads, since both fail with GitHub.
FAILS=0; FAILS_SINCE=0
read_failed() {  # <what>
  [ "$FAILS" -gt 0 ] || FAILS_SINCE=$(poll_awake)
  FAILS=$((FAILS + 1))
  ! poll_broken "$FAILS" "$FAILS_SINCE" || fail "cannot read $URL: $1"
  return 1
}

read_claim() {  # sets CLAIM
  CLAIM=$("$HERE/claim-issue.sh" "$REPO" "$N") || CLAIM=""
  case "$CLAIM" in
    result=UNCLAIMED\ *|result=OWN\ *|result=FOREIGN\ *) FAILS=0 ;;
    *reason=not-found*) fail "$URL is not an issue this account can see" ;;
    *) read_failed "claim read answered '$CLAIM'" ;;
  esac
}

read_state() {  # sets STATE and WHY
  local out
  out=$("$HERE/fetch-issue-state.sh" "$REPO" "$N" 2>/dev/null) || out=""
  IFS=' ' read -r STATE WHY < <(printf '%s\n' "$out" | head -1 \
    | jq -r '.issues[0] | "\(.state) \(.state_reason // "no reason given")"' 2>/dev/null) || true
  case "$STATE" in
    OPEN|CLOSED) FAILS=0 ;;
    *) read_failed "state read answered '$(printf '%s' "$out" | tail -1)'" ;;
  esac
}

start_session() {  # sets SESSION
  local name out args
  name=$(session_name "$REPO" "$N")
  args=(--json --bg --no-parent --outlive-parent --name "$name" --cwd "$DIR")
  [ -z "$SPACE" ] || args+=(--label "herdr.space=$SPACE")
  out=$(hc run "${args[@]}" -- "${AGENT[@]}" "resolve $URL") \
    || fail "no session started for $URL, for the reason hc gives above"
  # The address rather than the name, which a later terminal can take.
  SESSION=$(printf '%s' "$out" | jq -r '.address // empty' 2>/dev/null) || SESSION=""
  [ -n "$SESSION" ] || fail "no session address for $URL in: $out"
  log "started $name ($SESSION) on $URL"
}

# Herdr's app turns `keep` on for a terminal in its window, some time after it
# starts, and a kept terminal whose program is killed comes back as a live shell.
# Off, a killed session reads as ended, and a killed queue as exited.
keep_off() {
  local t
  for t in "${HC_TERMINAL_ID:-}" "$SESSION"; do
    [ -z "$t" ] || hc keep "$t" --off >/dev/null 2>&1 || true
  done
}

# Only an answer that says so ends a session: an `hc` that cannot be reached is
# not one. 3 is its exit for a terminal that does not exist.
session_live() {
  [ -n "$SESSION" ] || return 1
  local out rc=0
  out=$(hc get --json "$SESSION" 2>/dev/null) || rc=$?
  [ "$rc" != 3 ] || return 1
  [ "$rc" = 0 ] || return 0
  [ "$(printf '%s' "$out" | jq -r '.state' 2>/dev/null)" != finished ]
}

# The message is typed into an agent as its operator's, and anyone who can comment
# on the issue writes the claim's id, so only an id-shaped one goes in.
holder() {
  local claim id=""
  claim=$("$HERE/claim-issue.sh" "$REPO" "$N") || claim=""
  case "$claim" in
    result=UNCLAIMED\ *) echo "Nobody has claimed it." ;;
    result=OWN\ *|result=FOREIGN\ *)
      [[ ! "$claim" =~ ^result=[A-Z]+\ claim=([A-Za-z0-9-]+)\ at= ]] || id="${BASH_REMATCH[1]}"
      echo "It is claimed: session=${id:-unknown} assignees=${claim##* assignees=}." ;;
    *) echo "Its claim could not be read." ;;
  esac
}

tell_launcher() {  # sets TOLD once there is nothing left to try
  local text
  text="The queue is waiting on $URL, which is open with no session of the queue's on it. $(holder) The queue goes on once the issue closes. If nobody is working on it, the operator resolves it in a session of their own."
  if [ -z "$LAUNCHER" ]; then
    log "$text (not sent: no launching terminal)"; TOLD=1
  elif hc send "$LAUNCHER" "$text" >/dev/null 2>&1; then
    log "$text (sent to $LAUNCHER)"; TOLD=1
  elif [ -z "$REFUSED" ]; then
    log "$text (not sent yet: $LAUNCHER did not take it)"; REFUSED=1
  fi
}

SELF=""
[ -z "${HC_TERMINAL_ID:-}" ] || SELF=$(hc get --json "$HC_TERMINAL_ID" 2>/dev/null) || SELF=""
LAUNCHER=$(printf '%s' "$SELF" | jq -r '.parent // empty' 2>/dev/null) || LAUNCHER=""
SPACE=$(printf '%s' "$SELF" | jq -r '.labels["herdr.space"] // empty' 2>/dev/null) || SPACE=""

poll_init
for I in "${!URLS[@]}"; do
  URL="${URLS[$I]}"; DIR="${DIRS[$I]}"
  [[ "$URL" =~ $URL_SHAPE ]]
  REPO="${BASH_REMATCH[1]}"; N="${BASH_REMATCH[2]}"
  # The claim first: it alone tells a missing issue from an outage.
  until read_claim; do poll_nap; done
  until read_state; do poll_nap; done
  if [ "$STATE" = CLOSED ]; then log "skipped $URL: already closed ($WHY)"; continue; fi

  SESSION=""; TOLD=""; REFUSED=""
  case "$CLAIM" in result=UNCLAIMED\ *) start_session ;; esac
  while [ "$STATE" = OPEN ]; do
    keep_off
    if [ -z "$TOLD" ] && ! session_live; then tell_launcher; fi
    poll_nap
    until read_state; do poll_nap; done
  done
  log "finished $URL: closed ($WHY)"
done
log "queue done"
