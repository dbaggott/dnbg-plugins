#!/usr/bin/env bash
# Block until something a caller should act on happens to a pull request, print
# what it was, and exit. Spawned as a background task; when it returns, the
# caller acts and re-arms with the line this prints.
#
#   watch-pr.sh <owner/repo> <pr> [<last_head>] [<since>] [<slug>] \
#     --role=author|reviewer [--was-draft] [--last-verdict=<sha>] \
#     [--last-checks=<names>] [--last-checks-head=<sha>] [--merge-stage] \
#     [--round-dir=<dir>] [--now]
#
# Exactly one result line, then exit 0:
#   result=COMMITS  new_head=<sha> activity=0|1 now=<iso>   # someone pushed
#   result=ACTIVITY activity=1 now=<iso>                    # review/comment/reply, not the caller's
#   result=CHECKS   checks='<names>' [failed_tests='<names>'] now=<iso>
#                   # only a check stopped passing — author role only; failed_tests
#                   # is best effort, the `not ok` lines of the failing jobs' logs,
#                   # `; `-joined
#
# Any burst also carries `checks='<names>'` when a check on the head is failing,
# so a wake that is primarily something else still says the build is red. The
# set is level-triggered: `--last-checks` is what the caller has been TOLD is
# failing, which a recovery clears and an unreported failure does not advance.
# The value is shell-quoted in both places — forge check names contain spaces.
# `--last-checks-head` is the commit those conclusions ran on, and the pair is
# the unit: a check runs per-commit, so the same name failing on a later head is
# a different build, and the set is void anywhere but the head that produced it.
#   result=READY    new_head=<sha> activity=0|1 now=<iso>   # draft marked ready — only with --was-draft
#   result=DIRTY    now=<iso>                               # conflict with base — author role only
#   result=BLOCKED  cause=terminal now=<iso>                # nothing pending will clear it
#                                                           # — author role WITH --merge-stage only,
#                                                           # and only once two reads agree; see
#                                                           # TERMINAL_CONFIRM
#   result=CLOSED   state=MERGED|CLOSED                     # finished — stop watching
#   result=IDLE     [merge=behind|blocked|unrecognised:<v>] [since=<iso>] [window_left=<s>] now=<iso>
#                   # window_left: only this run ended, at lib-poll.sh's WINDOW_CEILING;
#                   # the window goes on in the re-arm line
#   result=ERROR    reason=<source> now=<iso>               # the watch is broken — do NOT re-arm
#                   # reason=role: the resolver refused the author's login (why, on stderr)
#
# Every result line also carries `act=<token>`, just before `now=` (last on a
# CLOSED, which has none): the branch the caller's reference prescribes for that
# result, role and stage. `act_for` below says where the values come from.
#
# Every result a caller re-arms from is preceded by a `── re-arm ──` line
# carrying the next invocation, whose `since` is that result's `now=` — except an
# IDLE still holding an unreported burst, which hands back the `since` it was
# armed with, as its `since=` field, so the next run re-observes what this one
# held. The first arm has
# no line to copy, so its `since` follows the first-arm rule in watch-issue.sh's
# header. A burst that is not checks-only also carries `── round ── <path>`: the
# watch runs pr-round.sh for the burst itself and writes its output to a
# `mktemp` file under `--round-dir` (default `${TMPDIR:-/tmp}`). When that fetch
# fails, or the burst is reported over failing reads, the burst carries
# `── next ──` in its place, the pr-round.sh call to run by hand. CLOSED, ERROR, DIRTY and BLOCKED carry
# neither — none of the four clears without a human, so a re-armed watch would
# report the same state on its next tick for as long as it kept being re-armed.
#
# The report a caller acts on starts at a `── report ──` line, printed once,
# before the first of the round, the re-arm line and the result, so
# `sed -n '/^── report ──$/,$p'` reads the whole of it in one call and skips the
# heartbeats and the activity summary. It anchors on the marker rather than on
# `result=` because an inlined round carries pr-round.sh's own result line, whose
# verdict and `_src` fields the caller reads. A round of at most
# ROUND_INLINE_MAX bytes is printed whole after its `── round ──` line and closed
# by `── end round ──`; a larger one is left in its file. A checks-only wake whose failing jobs print no `not ok` line
# carries, in place of a round, each job's log up to its last `##[error]` line
# (at most FAILED_LOG_LINES lines, for at most FAILED_LOG_JOBS jobs), each under
# `── failed log ── <job id>`.
#
# --now reads once, with no settle, for a caller that has been told something
# landed and has stopped its background watch. It reports what is new as any run
# does, or IDLE with `act=rearm`, and its re-arm line never carries --now. A run
# that delivers no round (IDLE, or a red build alone) hands back the head,
# `since` and verdict it was given, so a post GitHub does not show yet is left
# for the next watch. For the same reason a round it does deliver re-arms with
# `since` at the newest activity it saw, not at `now=`. A failed or degraded read is retried, READ_TRIES reads in
# all, then ends as that IDLE. It never stops on DIRTY or BLOCKED: those are the
# next watch's to report, except as the `merge=DIRTY` a burst carries.
#
# WHAT --role CHANGES, since it is not a label. An author and a reviewer want
# mirror images of each other from one PR, and taking it as an argument is what
# removes the caller's choice of which watcher to run:
#
#   author    waits for a verdict. Its own pushes are not news, so COMMITS is not
#             a wake. It owns the merge, so DIRTY is. Ignores the author role's
#             login, the resolver's answer: the author App's, or the operator's
#             when the role falls back. Shorter window — quiet here is suspect.
#
# --merge-stage says the review is over and the wait is now for the merge, which
# is the only point at which a terminal block is worth stopping for. Before it,
# a blocked PR is the ordinary state of one under review.
#   reviewer  waits for a push. COMMITS is the wake; merge state is not its
#             business, and a red build is not a wake: it rides on the next
#             burst as `checks=`. Ignores the bot's login. Longer window —
#             quiet is normal.
#
# ⚠️ THE SLUG IS WHOSE ACTIVITY TO IGNORE, AND THE TWO ROLES IGNORE DIFFERENT
# PEOPLE. Defaulting it without a role hands a reviewer watch the operator's
# login, which excludes the wrong identity and leaves the watch waking on its own
# posts. An empty slug excludes nobody — the same failure with no argument to
# blame — so it is refused.
set -euo pipefail
unset GH_TOKEN   # use the dev's own (non-expiring) gh auth for the long poll

_poll_argv="$*"

REPO=""; PR=""; LAST_HEAD=""; SINCE=""; SLUG=""
ROLE=""; WAS_DRAFT=0; LAST_VERDICT=""; LAST_CHECKS=""; LAST_CHECKS_HEAD=""; MERGE_STAGE=0
ROUND_DIR=""; ONCE=0
bad=0; pos=0
for arg in "$@"; do
  case "$arg" in
    --role=*)         ROLE="${arg#--role=}" ;;
    --was-draft)      WAS_DRAFT=1 ;;
    --last-verdict=*) LAST_VERDICT="${arg#--last-verdict=}" ;;
    --last-checks=*)  LAST_CHECKS="${arg#--last-checks=}" ;;
    --last-checks-head=*) LAST_CHECKS_HEAD="${arg#--last-checks-head=}" ;;
    --merge-stage)    MERGE_STAGE=1 ;;
    --now)            ONCE=1 ;;
    --round-dir=*)    ROUND_DIR="${arg#--round-dir=}" ;;
    --*)              bad=1 ;;
    *) pos=$(( pos + 1 ))
       case $pos in
         1) REPO="$arg" ;; 2) PR="$arg" ;; 3) LAST_HEAD="$arg" ;;
         4) SINCE="$arg" ;; 5) SLUG="$arg" ;; *) bad=1 ;;
       esac ;;
  esac
done

# Before lib-poll.sh, which applies its own `WINDOW` default the moment it is
# sourced — set after, this never fires and both roles silently get the long one.
WINDOW=${WINDOW:-$([ "$ROLE" = author ] && echo 1800 || echo 21600)}

# shellcheck source=./lib-poll.sh
. "$(dirname "$0")/lib-poll.sh"
# shellcheck source=./lib-watch.sh
. "$(dirname "$0")/lib-watch.sh"
# shellcheck source=./lib-activity.sh
. "$(dirname "$0")/lib-activity.sh"
# shellcheck source=./lib-role.sh
. "$(dirname "$0")/lib-role.sh"

HERE="$(cd "$(dirname "$0")" && pwd)"

report_started=0
report_start() {
  [ "$report_started" = 1 ] && return 0
  report_started=1
  printf '── report ──\n'
}

fatal() { report_start; echo "result=ERROR reason=$1 act=read now=$(poll_now_iso)"; exit 0; }

# Enumerated rather than a range: bracket ranges match in collation order, which
# under bash 3.2 in a UTF-8 locale interleaves case, so `a-f` would span
# `a A b B …` and the uppercase rejection would become a silent no-op on stock
# macOS while passing on CI.
sha_ok() {
  case $1 in
    '') return 0 ;;
    *[!0123456789abcdef]*) return 1 ;;
    *) [ "${#1}" = 40 ] ;;
  esac
}

case "$ROLE" in author|reviewer) ;; *) bad=1 ;; esac
[ -n "$REPO" ] && [ -n "$PR" ] || bad=1
case "$PR" in ''|*[!0-9]*) bad=1 ;; esac
sha_ok "$LAST_HEAD" || bad=1
sha_ok "$LAST_VERDICT" || bad=1
sha_ok "$LAST_CHECKS_HEAD" || bad=1
[ -n "$SINCE" ] || SINCE="1970-01-01T00:00:00Z"
# Absolute, so the `── round ──` path and the re-arm line mean the same file from
# whatever directory the caller reads or re-arms them in.
case $ROUND_DIR in /*|'') ;; *) ROUND_DIR="$PWD/$ROUND_DIR" ;; esac

# The author's login comes from the resolver. A reviewer's is its bot's, which
# its caller reads from the same resolver and passes, so that role has to be told.
if [ -z "$SLUG" ] && [ "$ROLE" = author ] && [ "$bad" = 0 ]; then
  SLUG=$(role_login author "$REPO")
  # The resolver's own reason is on stderr; bad-args would point at the arguments.
  [ -n "$SLUG" ] || fatal role
fi
[ -n "$SLUG" ] || bad=1

# A result line rather than a die: callers read a MISSING one as "the task was
# killed, re-read HEAD", so exiting silently would make a typo present as the
# vanished watch the tracing exists to keep legible.
[ "$bad" = 1 ] && fatal bad-args

# Sized for an author's round, which is a burst — reply to three threads, then
# push the fix. A reviewer's round is one write, needing only enough to cover
# skew between sources.
SETTLE=${SETTLE:-45}
SETTLE_MAX=${SETTLE_MAX:-300}

# Sized so a findings round with its replies prints whole while a reviewer's
# round, which carries the diff, usually stays in its file.
ROUND_INLINE_MAX=${ROUND_INLINE_MAX:-8192}
FAILED_LOG_LINES=${FAILED_LOG_LINES:-30}
FAILED_LOG_JOBS=${FAILED_LOG_JOBS:-3}

# Seconds between the read that first classifies a merge-stage block as terminal
# and the re-read that confirms it. A poll has been seen to find every check
# finished and the PR still BLOCKED, with the PR clean seconds later — most
# likely GitHub recomputing `mergeStateStatus` after the check rollup — and that
# wait classifies as terminal.
# Stopping on that read ends the merge wait with no re-arm line, on a PR that
# turns clean seconds later. A fixed delay rather than the next tick on the
# curve, which at the merge stage can be minutes and would hold back a real
# terminal report by as much.
TERMINAL_CONFIRM=${TERMINAL_CONFIRM:-10}
case $TERMINAL_CONFIRM in ''|0*|*[!0-9]*) fatal bad-args ;; esac

# How many reads a --now run makes before it gives up, and the seconds between.
READ_TRIES=${READ_TRIES:-3}
READ_RETRY=${READ_RETRY:-3}
reads_failed=0

poll_init

saw_commits=0; saw_activity=0; saw_ready=0; saw_checks=""
new_head=""; verdict_sha=""; verdict_state=""; checks_now=""
# What the caller has been told is failing. Not simply the latest reading: a
# recovery has to clear it or the same check failing twice is reported once, and
# a failure seen but held back by a settle must not advance it or the caller is
# told it was handled when it was never reported.
checks_baseline="$LAST_CHECKS"
# The commit that baseline's conclusions ran on. Without it the set is just
# names, and names are all a caller re-arming after their own push carries
# forward — see where it is compared, below.
checks_head="$LAST_CHECKS_HEAD"
last_json=""
obs_head="$LAST_HEAD"; obs_new=0; obs_newc=0; obs_verdict=""
# What the caller has HANDLED, which only a report advances — as against
# `obs_head`, what this run has SEEN, which stops it re-detecting one move every
# tick. Sharing them advances the head past a push the author role never
# reported, and the next round's diff then starts after that commit: it appears
# in none of them.
rearm_head="$LAST_HEAD"
settle_until=0; settle_cap=0; holding_draft=0; stop_merge=""; idle_merge=""; split_left=""
# Set by a merge-stage read that classified as terminal and not yet confirmed by
# a second; any other state read in between clears it. A failed read is no
# state, so it leaves it as it was.
terminal_seen=0
# Stamped once per report, so the re-arm line's `since` and `now=` are one value.
NOW=""
J=""; RAWC="[]"

# A check name is forge-supplied and routinely contains a space — `build
# (macos-latest)` is what a default matrix job is called — so anywhere a name is
# printed it is quoted. Unquoted, the re-arm line is a syntax error rather than a
# command, and a result line splits into fields nobody can parse.
shq() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

# `WINDOW=` is carried because the line's whole contract is that running it
# continues THIS watch. merge-wait.md arms a six-hour wait explicitly, and a bare
# command silently drops it back to the role default on the first wake — after
# which the skill reports a thirty-minute idle as six hours with no merge.
#
# `${3-}` rather than `${3:-}` on the verdict: empty is a deliberate value there
# ("no verdict handled yet"), so `:-` would substitute the mutated state back in
# and mark a verdict handled that no run ever reported.
rearm_cmd() {  # [head] [since] [verdict]
  printf '%s "%s/watch-pr.sh" %s %s %s %s %s --role=%s%s --last-verdict=%s --last-checks=%s --last-checks-head=%s' \
    "$(poll_window_env "$split_left")" "$HERE" "$REPO" "$PR" "${1:-${rearm_head:-\"\"}}" "${2:-$NOW}" \
    "$SLUG" "$ROLE" \
    "$([ "$WAS_DRAFT" = 1 ] && [ "$saw_ready" = 0 ] && printf ' --was-draft' || true)$([ "$MERGE_STAGE" = 1 ] && printf ' --merge-stage' || true)$([ -n "$ROUND_DIR" ] && printf ' --round-dir=%s' "$(shq "$ROUND_DIR")" || true)" \
    "${3-${verdict_sha:-$LAST_VERDICT}}" "$(shq "$checks_baseline")" "$checks_head"
}

# The arguments this run STARTED with. A run that reports nothing has handled
# nothing, so that is what it must hand back — advancing `since` past activity it
# is still holding deletes that activity rather than deferring it.
ORIG_HEAD="${LAST_HEAD:-\"\"}"; ORIG_SINCE="$SINCE"; ORIG_VERDICT="$LAST_VERDICT"

emit_activity() {
  [ "$saw_activity" = 1 ] || return 0
  { printf '%s' "${last_json:-}" | jq -c --arg s "$SINCE" --arg slug "$SLUG" "$ACTIVITY_JQ_REVIEWS" 2>/dev/null || true
    printf '%s' "${RAWC:-}"  | jq -c --arg s "$SINCE" --arg slug "$SLUG" "$ACTIVITY_JQ_INLINE"  2>/dev/null || true
  } | jq -c "$ACTIVITY_JQ_SUMMARY" 2>/dev/null || true
}

# The burst's pr-round.sh call, which emit_round makes and emit_next prints.
# `<since-sha>` is the one argument that may be empty.
round_args() { ROUND_ARGS=("$REPO" "$PR" "$LAST_HEAD" "$SINCE" "$SLUG"); }

emit_next() {
  local a out=""
  round_args
  for a in "${ROUND_ARGS[@]}"; do out="$out ${a:-\"\"}"; done
  printf '── next ──\n'
  printf '"%s/pr-round.sh"%s\n' "$HERE" "$out"
}

# 0 when the burst is reported because GitHub reads are failing, where a fetch
# now would fail too, so the caller is handed the call to make later.
fetch_round=1

# The round emit_next names, fetched here so the caller's first turn reads it
# instead of spending a turn on the fetch. A fetch that fails, writes nothing, or
# ends on anything but `result=OK` falls back to emit_next. A source pr-round.sh
# names as failed is still `result=OK`: its `_src` fields say so to the reader.
emit_round() {
  local dir="${ROUND_DIR:-${TMPDIR:-/tmp}}" head="${obs_head:-none}" f=""
  if [ "$fetch_round" = 0 ]; then
    echo "watch-pr.sh: GitHub reads are failing, so the round is not fetched; the call to run follows" >&2
    emit_next; return 0
  fi
  round_args
  if mkdir -p "$dir" 2>/dev/null \
     && f=$(mktemp "$dir/pr-round-$PR-${head:0:12}.XXXXXX" 2>/dev/null) \
     && "$HERE/pr-round.sh" "${ROUND_ARGS[@]}" > "$f" \
     && tail -1 "$f" | grep -q '^result=OK'; then
    printf '── round ── %s\n' "$f"
    if [ "$(wc -c < "$f")" -le "$ROUND_INLINE_MAX" ]; then
      cat "$f"
      printf '── end round ──\n'
    fi
    return 0
  fi
  if [ -n "$f" ] && [ ! -s "$f" ]; then rm -f "$f"; f=""; fi
  echo "watch-pr.sh: the round fetch failed, so the call to run follows${f:+; its output is in $f}" >&2
  emit_next
}

verdict_field() {
  [ -n "$verdict_sha" ] && printf ' verdict_sha=%s verdict=%s' "$verdict_sha" "$verdict_state" || true
}

# The `act=` value: the branch the caller's reference prescribes for <result> in
# this role and stage — `reviewer/references/watch.md` for a reviewer, and
# `git-workflow/references/watch-results.md` and `merge-wait.md` for an author,
# each of which tables the values. Where the reference branches on something this
# script cannot see, the value is `read`, which sends the caller back to it: a
# reviewer's CLOSED, since only it knows whether it is in issue mode, where CLOSED
# means re-discover; an author's DIRTY, since only it knows whether the PR is
# stacked, which it rebases rather than asking about. ERROR is always `read`.
act_for() {  # <result> [window_left]
  case "$1:$ROLE" in
    COMMITS:*|ACTIVITY:*|READY:*) echo round ;;
    IDLE:reviewer) echo rearm ;;
    CHECKS:author) echo fix ;;
    CLOSED:author) echo cleanup ;;
    BLOCKED:author) echo report ;;
    # A --now run had no window to run out. A run cut short at the ceiling goes
    # on, and so does a merge-stage window whose `merge=` names a cause with a
    # remedy. Any other author IDLE is news: at the review stage a reviewer that
    # never answered, at the merge stage a merge that never came.
    IDLE:author)
      if [ "$ONCE" = 1 ] || [ -n "${2:-}" ] || { [ "$MERGE_STAGE" = 1 ] && [ -n "$idle_merge" ]; }; then
        echo rearm
      else
        echo report
      fi ;;
    *) echo read ;;
  esac
}

# IDLE is reachable with a burst still held: the draft hold gates the release but
# not the window. Nothing was reported, so the re-arm hands back the state this
# run was given — the hold survives, and the next run re-observes what this one
# saw instead of it being filtered out by an advanced `since`.
report_idle() {
  local held=""
  NOW=$(poll_now_iso)
  if [ "$ONCE" = 0 ]; then
    split_left=$(poll_split_left)
  elif [ "$MERGE_STAGE" = 0 ]; then
    # `merge=` explains a window that ran out, and a block is normal in review.
    idle_merge=""
  fi
  report_start
  if [ "$ONCE" = 1 ] || have_burst; then
    watch_rearm "$(rearm_cmd "$ORIG_HEAD" "$ORIG_SINCE" "$ORIG_VERDICT")"
    held=" since=$ORIG_SINCE"
  else
    watch_rearm "$(rearm_cmd)"
  fi
  echo "result=IDLE${idle_merge:+ merge=$idle_merge}$held$(poll_window_field "$split_left") act=$(act_for IDLE "$split_left") now=$NOW"; exit 0
}

# Whether a failing check is a wake on its own. Only the author acts on a red
# build alone; for the reviewer the failure is held to ride on its next burst as
# `checks=`, and a window with nothing else in it ends on IDLE, the baseline
# unadvanced.
checks_wake() { [ "$ROLE" = author ]; }

# Whether anything is still worth waking the caller for. A settle can outlive its
# own reason — a red check that goes green again while the window holds — and
# reporting an empty burst emits a bare `ACTIVITY activity=1` for activity that
# never happened. One entry per thing that starts a settle; a verdict counts,
# since a verdict standing at HEAD is a wake on its own with no flag set.
have_burst() {
  [ "$saw_ready" = 1 ] || [ "$saw_commits" = 1 ] || [ "$saw_activity" = 1 ] \
    || { [ -n "$saw_checks" ] && checks_wake; } || [ -n "$verdict_sha" ]
}

# A burst in hand outranks ERROR: the activity is real, and reporting ERROR
# instead sends the caller to re-arm straight back into the failure having
# silently dropped what was already seen.
report_error() {
  fetch_round=0
  if [ "$settle_until" != 0 ] && [ "$holding_draft" = 0 ] && have_burst; then
    report_burst
  fi
  report_start
  echo "result=ERROR reason=$1 act=read now=$(poll_now_iso)"
  exit 0
}

# Read only on a checks-only wake, so it costs no tick. A check with no Actions
# job link, a log gh cannot fetch, or a runner that prints no TAP leaves
# `failed_tests` off rather than failing the report.
#
# The jobs endpoint rather than `gh run view --job`, which refuses while any
# other job in the run is still going — the usual state when one fails first.
# An older gh has no `--allow-escape-sequences`, and prints escapes without it.
# Each line of that log starts with its timestamp, so only a line the runner
# itself printed matches: a test's echoed output is indented under it.
#
# Sets FAILED_TESTS, and FAILED_LOGS: the `── failed log ──` blocks, which are
# printed only when no `not ok` line named a test. The log covers the whole job,
# post-job cleanup included, so a block ends at the job's last `##[error]` line,
# where the runner records the failing step, and a log with none gives none.
read_failures() {
  local job log block all="" n=0
  FAILED_TESTS=""; FAILED_LOGS=""
  while read -r job; do
    log=$({ gh api --allow-escape-sequences "repos/$REPO/actions/jobs/$job/logs" 2>/dev/null \
            || gh api "repos/$REPO/actions/jobs/$job/logs" 2>/dev/null || true; } \
          | awk '{ sub(/\r$/, ""); gsub("\033\\[[0-9;]*m", ""); print }')
    all="$all$log"$'\n'
    [ "$n" -lt "$FAILED_LOG_JOBS" ] || continue
    n=$(( n + 1 ))
    block=$(printf '%s\n' "$log" | awk -v job="$job" -v max="$FAILED_LOG_LINES" '
      { buf[NR] = $0 }
      /^[0-9][-0-9T:.Z]* ##\[error\]/ { last = NR }
      END {
        if (!last) exit
        print "── failed log ── " job
        for (i = (last > max ? last - max + 1 : 1); i <= last; i++) print buf[i]
      }')
    if [ -n "$block" ]; then FAILED_LOGS="$FAILED_LOGS$block"$'\n'; fi
  done < <(printf '%s' "$last_json" | jq -r '.checks[] | select(.state == "failure") | .url // empty' \
           | sed -n 's|.*/actions/runs/[0-9]*/job/\([0-9][0-9]*\).*|\1|p' | sort -u)
  FAILED_TESTS=$(printf '%s' "$all" | awk '
    match($0, /^[0-9][-0-9T:.Z]* not ok [0-9]+/) {
      t = substr($0, RSTART + RLENGTH); sub(/^ (- )?/, "", t)
      if (t != "" && !seen[t]++) out = out (out == "" ? "" : "; ") t
    }
    END { printf "%s", out }')
}

# The time of the latest post this run counted as new, or the `since` it was given.
newest_activity() {
  printf '%s' "$J" | jq -r --arg s "$SINCE" --arg slug "$SLUG" '
    [ $s, ((.reviews[]?, .comments[]?, .inline[]?)
        | select(.author != $slug and .author != ($slug + "[bot]")) | .at) ] | max'
}

report_burst() {
  local checks_only=0
  if [ -n "$saw_checks" ] && [ "$saw_ready" = 0 ] && [ "$saw_commits" = 0 ] \
     && [ "$saw_activity" = 0 ] && [ -z "$verdict_sha" ]; then checks_only=1; fi

  emit_activity
  # Stamped before the round is fetched, so activity landing during the fetch
  # falls after the re-arm's `since` and the next watch reports it.
  NOW=$(poll_now_iso)
  report_start
  # Withheld for a checks-only wake, which only the author gets: the round is
  # four requests over the diff, the bodies and the threads, and a red build is
  # neither a re-review nor a finding to answer.
  if [ "$checks_only" = 0 ]; then
    emit_round
  else
    read_failures || { FAILED_TESTS=""; FAILED_LOGS=""; }
    if [ -z "$FAILED_TESTS" ]; then printf '%s' "$FAILED_LOGS"; fi
  fi
  # The round spans from the head this run was armed with, so reporting is what
  # makes every move up to now handled.
  rearm_head="$obs_head"
  [ -n "$saw_checks" ] && checks_baseline="$saw_checks"
  if [ "$ONCE" = 1 ] && [ "$checks_only" = 1 ]; then
    watch_rearm "$(rearm_cmd "$ORIG_HEAD" "$ORIG_SINCE" "$ORIG_VERDICT")"
  elif [ "$ONCE" = 1 ]; then
    watch_rearm "$(rearm_cmd "" "$(newest_activity)")"
  else
    watch_rearm "$(rearm_cmd)"
  fi
  local ck="" mg=""
  [ -n "$saw_checks" ] && ck=" checks=$(shq "$saw_checks")"
  [ -n "$stop_merge" ] && mg=" merge=$stop_merge"
  # A verdict excludes this arm deliberately: CHECKS sends the author to the
  # build, not to the review, and the re-arm marks the verdict handled — so
  # reducing an unhandled verdict to CHECKS loses it until the IDLE backstop
  # notices an approval standing at HEAD, a window later.
  if [ "$checks_only" = 1 ]; then
    echo "result=CHECKS checks=$(shq "$saw_checks")${FAILED_TESTS:+ failed_tests=$(shq "$FAILED_TESTS")}$mg act=$(act_for CHECKS) now=$NOW"
    exit 0
  fi
  if [ "$saw_ready" = 1 ]; then
    echo "result=READY new_head=$new_head activity=$saw_activity$ck$mg$(verdict_field) act=$(act_for READY) now=$NOW"
  elif [ "$saw_commits" = 1 ]; then
    echo "result=COMMITS new_head=$new_head activity=$saw_activity$ck$mg$(verdict_field) act=$(act_for COMMITS) now=$NOW"
  else
    echo "result=ACTIVITY activity=$saw_activity$ck$mg$(verdict_field) act=$(act_for ACTIVITY) now=$NOW"
  fi
  exit 0
}

# DIRTY and a terminal block carry no re-arm line, for the reason CLOSED and
# ERROR carry none: neither clears without a human, so a caller re-arming from
# one wakes on the same state every tick until someone intervenes.
report_stop() {  # <result> [extra]
  # The trace is the only record of what the stopping poll saw: the result line
  # carries the cause alone, and the state may have moved by the time anyone looks.
  poll_log "stop result=$1 merge=${MSTATUS-} cause=${MCAUSE-}"
  # Anything already in hand rides out first, carrying the block as a field. The
  # caller then re-arms from that line and gets the bare stop once the new run
  # reads the state again (twice, for a terminal block),
  # so nothing is lost and the stop still happens.
  if have_burst; then stop_merge="$1"; report_burst; fi
  report_start
  echo "result=$1${2:+ $2} act=$(act_for "$1") now=$(poll_now_iso)"
  exit 0
}

# A terminal sighting awaiting its confirming read waits the fixed delay, failed
# reads in between included, so the confirmation always lands that long after it.
nap() {
  if [ "$terminal_seen" = 1 ]; then poll_nap "$TERMINAL_CONFIRM"; else poll_nap; fi
}

# After a read a --now run cannot use: wait for the next one, or end the run.
retry_read() {
  reads_failed=$(( reads_failed + 1 ))
  [ "$reads_failed" -lt "$READ_TRIES" ] || report_idle
  poll_nap "$READ_RETRY"
}

while :; do
  OUT=$("$HERE/fetch-pr-state.sh" "$REPO" "$PR" 2>/dev/null) || OUT=""
  # The tick's one clock read, after the fetch so every deadline below is fresh.
  poll_tick; tick_at=$(poll_now)
  LINE=$(printf '%s\n' "$OUT" | tail -1)
  J=$(printf '%s\n' "$OUT" | sed '$d')
  [ -n "$J" ] && last_json="$J"

  ok=0
  case "$LINE" in
    result=OK*)
      ok=1; watch_ok pr-view
      case "$LINE" in
        *degraded=inline-comments*) watch_fail inline-comments report_error ;;
        *)                          watch_ok inline-comments ;;
      esac ;;
    *reason=pr-view-shape*) watch_fail_shape pr-view report_error ;;
    *reason=bad-args*|*reason=unsupported-forge*) fatal "$(r="${LINE#*reason=}"; printf %s "${r%% *}")" ;;
    *reason=*)              watch_fail "$(printf '%s' "$LINE" | sed -n 's/.*reason=\([^ ]*\).*/\1/p')" report_error ;;
    *)                      watch_fail pr-view report_error ;;
  esac

  if [ "$ok" = 0 ] && [ "$ONCE" = 1 ]; then retry_read; continue; fi
  if [ "$ok" = 0 ]; then
    poll_reset
    if [ "$settle_until" != 0 ] && [ "$holding_draft" = 0 ] \
       && [ "$tick_at" -ge "$settle_cap" ] && have_burst; then
      fetch_round=0
      report_burst
    fi
    { [ "$settle_until" = 0 ] || [ "$holding_draft" = 1 ]; } && poll_timed_out && report_idle
    nap; continue
  fi

  STATE=$(printf '%s' "$J" | jq -r '.state')
  DRAFT=$(printf '%s' "$J" | jq -r '.draft')
  HEAD=$(printf '%s' "$J" | jq -r '.head')
  # Guarded like `last_json`: a degraded tick carries `[]` for this half, and
  # overwriting on one empties the summary for a burst whose activity was inline
  # comments in the first place.
  case "$LINE" in
    *degraded=inline-comments*) ;;
    *) RAWC=$(printf '%s' "$J" | jq -c '.inline') ;;
  esac

  if [ "$STATE" = MERGED ] || [ "$STATE" = CLOSED ]; then
    report_start
    echo "result=CLOSED state=$STATE act=$(act_for CLOSED)"; exit 0
  fi

  # Reporting from half a read would advance `since` past the half it missed.
  if [ "$ONCE" = 1 ] && [[ "$LINE" == *degraded=* ]]; then retry_read; continue; fi

  [ -z "$obs_head" ] && [ -n "$HEAD" ] && obs_head="$HEAD"

  # Reset before the first thing that can set it, not after — the checks block
  # below sets it where the set moves.
  changed=0

  # Level-triggered, like the verdict: a conclusion is current state, so counting
  # it as an event wakes on one red build forever, and filtering it by `since`
  # loses one that landed while no watch was running.
  # `unique`, since two workflows can each fail a check of the same name.
  checks_now=$(printf '%s' "$J" | jq -r '
    [ .checks[] | select(.state == "failure") | .name ] | unique | join(",")')
  # A conclusion belongs to the commit it ran on, so a baseline gathered on any
  # other head says nothing about this one — two builds of the same check share
  # a name and nothing else. Comparing names alone marks a check that is red on
  # both sides of a push already-handled, and the caller is never told the new
  # commit is red. The head has to be carried because it cannot be inferred: an
  # author re-arming after their own push passes the new head with the old
  # head's baseline, which is indistinguishable from a re-arm on the same head.
  if [ -n "$HEAD" ] && [ "$checks_head" != "$HEAD" ]; then
    checks_baseline=""; checks_head="$HEAD"
  fi
  # Green clears the baseline; a failure only advances it once it has been
  # reported, which a settle in progress defers. Green also withdraws a failure
  # not yet reported — a check that recovers inside the settle it triggered is
  # not news, and reporting it names a red build the caller would find green.
  #
  # `changed` is set where the set MOVES, not while it is non-empty. A standing
  # failure is level state and stays set until it is reported, so charging it
  # every tick resets the backoff curve every tick — which on a draft hold, where
  # the burst is never released, pins the poll at the curve's floor for the whole
  # window.
  if [ -z "$checks_now" ]; then
    checks_baseline=""; saw_checks=""
  elif [ "$checks_now" = "$checks_baseline" ]; then
    # Exactly what the caller was already told is failing, so there is nothing
    # outstanding — including when a partial recovery brought the set back to it.
    # Keeping a stale name here reports a check they would find green, and then
    # advances the baseline onto a set that never existed.
    saw_checks=""
  else
    checks_wake && [ "$checks_now" != "$saw_checks" ] && changed=1
    saw_checks="$checks_now"
  fi

  new_reviews=$(printf '%s' "$J" | jq -r --arg s "$SINCE" --arg slug "$SLUG" '
    [ (.reviews[]?, .comments[]?)
      | select(.at > $s)
      | select(.author != $slug and .author != ($slug + "[bot]")) ] | length')
  new_inline=$(printf '%s' "$J" | jq -r --arg s "$SINCE" --arg slug "$SLUG" '
    [ .inline[]? | select(.at > $s)
      | select(.author != $slug and .author != ($slug + "[bot]")) ] | length')

  verdict_line=$(printf '%s' "$J" | jq -r --arg head "$HEAD" --arg slug "$SLUG" '
    [ .reviews[]?
      | select(.state == "APPROVED" or .state == "CHANGES_REQUESTED" or .state == "DISMISSED")
      | select(.author != $slug and .author != ($slug + "[bot]")) ]
    | (last // {}) | select((.sha // "") == $head) | "\(.sha) \(.state)"')

  if [ "$WAS_DRAFT" = 1 ] && [ "$DRAFT" = false ] && [ "$saw_ready" = 0 ]; then
    saw_ready=1; new_head="$HEAD"
  fi
  if [ "$WAS_DRAFT" = 1 ] && [ "$DRAFT" = true ]; then holding_draft=1; else holding_draft=0; fi

  if [ -n "$HEAD" ] && [ "$HEAD" != "$obs_head" ]; then
    # An author's own push is not news to the author.
    if [ "$ROLE" = reviewer ]; then saw_commits=1; changed=1; new_head="$HEAD"; fi
    obs_head="$HEAD"
  fi
  if [ "$new_reviews" -gt "$obs_new" ] || [ "$new_inline" -gt "$obs_newc" ]; then
    saw_activity=1; changed=1; obs_new="$new_reviews"; obs_newc="$new_inline"
  fi
  if [ -n "$verdict_line" ]; then
    vsha="${verdict_line%% *}"
    # Two different facts, so two variables. `obs_verdict` stops one standing
    # verdict from re-triggering the settle on every tick; `LAST_VERDICT` is what
    # the CALLER has handled, and only a report may advance it. Sharing one hands
    # back a verdict no run reported, which suppresses it if the head ever
    # returns to that SHA.
    if [ "$vsha" != "$LAST_VERDICT" ] && [ "$vsha" != "$obs_verdict" ]; then
      verdict_sha="$vsha"; verdict_state="${verdict_line#* }"; changed=1
      obs_verdict="$vsha"
    fi
  else
    # No verdict stands at the current head — a push moved past the one seen
    # earlier in this run. The field means "a verdict stands at HEAD", so
    # reporting it alongside the push that invalidated it says the new head is
    # approved when nobody has read it.
    verdict_sha=""; verdict_state=""
  fi

  # Merge state is the author's business — they own the merge. A reviewer
  # watching the same PR has nothing to do about a conflict with base.
  #
  # Read AFTER the tick's activity, not before: a comment landing in the same
  # poll interval as a conflict would otherwise be answered with a bare `DIRTY`
  # that carries no re-arm line, and the caller re-spawns off a fresh clock —
  # filtering that comment out for good. `report_stop` folds anything in hand.
  # `watch-issue.sh` orders its closure branch the same way, for the same reason.
  if [ "$ROLE" = author ]; then
    MSTATUS=$(printf '%s' "$J" | jq -r '.merge.status')
    MCAUSE=$(printf '%s' "$J" | jq -r '.merge.cause // ""')
    # A base that moved on does NOT stop the watch. It clears with one "Update
    # branch" click and, under a merge queue, often without one — so ending the
    # wait on it loses the merge this stage exists to catch. It rides out on the
    # window's own IDLE instead, which is where the caller is already told to
    # look for why nothing merged.
    idle_merge=""
    [ "$MSTATUS" = behind ] && idle_merge=behind
    # Surfaced rather than acted on: the remedy is a person re-running
    # tests/fixtures/capture-enums.sh and deciding what the new value means, so
    # the watch keeps running and names it on the window it was going to report
    # anyway. Silent is the one thing it must not be.
    [ "$MSTATUS" = unrecognised ] && idle_merge="unrecognised:$MCAUSE"
    # A conflict is worth stopping for at any stage — it is never the normal
    # state of a PR, and nothing the reviewer does clears it.
    if [ "$MSTATUS" = dirty ]; then
      [ "$ONCE" = 1 ] || report_stop DIRTY
      stop_merge=DIRTY
    fi
    # A terminal block is only a stop once the review is over. While a review is
    # running it is the NORMAL state of a healthy PR: with
    # `required_conversation_resolution` on, one open thread makes GitHub report
    # BLOCKED, and with no required approver `reviewDecision` is empty, so the
    # cause falls through to terminal. Stopping there ends the review watch on
    # its first tick, every round, for the ordinary reason that a reviewer has
    # opened a thread. `--merge-stage` is what says the review is done.
    #
    # And only once a second read, TERMINAL_CONFIRM seconds on, agrees: see the
    # knob for the race a single read loses.
    #
    # Either way the window's IDLE names it, including a merge-stage window that
    # closes before the confirming read.
    if [ "$MSTATUS" = blocked ] && [ "$MCAUSE" = terminal ]; then
      idle_merge=blocked
      if [ "$MERGE_STAGE" = 1 ]; then
        [ "$terminal_seen" = 1 ] && report_stop BLOCKED "cause=terminal"
        terminal_seen=1
        poll_log "merge=blocked cause=terminal unconfirmed"
      fi
    else
      terminal_seen=0
    fi
  fi

  [ "$saw_ready" = 1 ] && report_burst

  if [ "$ONCE" = 1 ]; then
    if [ "$holding_draft" = 0 ] && have_burst; then report_burst; fi
    report_idle
  fi

  if [ "$changed" = 1 ]; then
    poll_reset
    [ "$settle_until" = 0 ] && settle_cap=$(( tick_at + SETTLE_MAX ))
    settle_until=$(( tick_at + SETTLE ))
  fi

  if [ "$settle_until" != 0 ] && [ "$holding_draft" = 0 ] \
     && { [ "$tick_at" -ge "$settle_until" ] || [ "$tick_at" -ge "$settle_cap" ]; }; then
    if have_burst; then
      report_burst
    else
      # Everything the settle was holding has been withdrawn. Drop back to
      # watching rather than reporting a burst with nothing in it.
      settle_until=0; settle_cap=0
    fi
  fi

  { [ "$settle_until" = 0 ] || [ "$holding_draft" = 1 ]; } && poll_timed_out && report_idle
  nap
done
