# A fake process table for lib-harness.sh's Claude entry, so a test controls
# which shell process the current call runs in and what command it carries.
# `load live-hooks`, then:
#
#   fake_ps_setup                       a stub `ps` first on PATH, CLAUDE_PID set
#   fake_shell <pid> <start> <argv>     a shell process, child of CLAUDE_PID
#   fake_caller <pid>                   the process every unknown pid descends from
#   live_hooks_setup <session-id>       the hooks ran for the current call
#
# The stub answers `ps [-ww] -o <field>= -p <pid>` for ppid, lstart, comm and
# command from $PS_TABLE/<pid>/<field>; a pid with no entry has the caller as
# its parent (FAKE_CALLER, else the one fake_caller set), which is how the
# test's own processes reach the fake shell.
# DNBG_PROC_ROOT points at a directory a test fills only to exercise the
# /proc path.

FAKE_CLAUDE_PID=4241

fake_ps_setup() {
  PS_TABLE="$BATS_TEST_TMPDIR/ps-table"
  mkdir -p "$PS_TABLE" "$BATS_TEST_TMPDIR/ps-bin" "$BATS_TEST_TMPDIR/proc"
  export PS_TABLE CLAUDE_PID=$FAKE_CLAUDE_PID DNBG_PROC_ROOT="$BATS_TEST_TMPDIR/proc"
  export XDG_STATE_HOME="${XDG_STATE_HOME:-$BATS_TEST_TMPDIR/state}"
  cat > "$BATS_TEST_TMPDIR/ps-bin/ps" <<'EOF'
#!/usr/bin/env bash
field= pid=
while [ "$#" -gt 0 ]; do
  case "$1" in
    -o) field=${2%=}; shift 2 ;;
    -p) pid=$2; shift 2 ;;
    *) shift ;;
  esac
done
if [ -f "$PS_TABLE/$pid/$field" ]; then cat "$PS_TABLE/$pid/$field"; exit 0; fi
if [ "$field" = ppid ] && [ ! -d "$PS_TABLE/$pid" ]; then
  if [ -n "${FAKE_CALLER:-}" ]; then echo "$FAKE_CALLER"; exit 0; fi
  if [ -f "$PS_TABLE/caller" ]; then cat "$PS_TABLE/caller"; exit 0; fi
fi
exit 1
EOF
  chmod +x "$BATS_TEST_TMPDIR/ps-bin/ps"
  PATH="$BATS_TEST_TMPDIR/ps-bin:$PATH"
}

fake_shell() {  # <pid> <start> <argv as ps prints it>
  mkdir -p "$PS_TABLE/$1"
  echo "$FAKE_CLAUDE_PID" > "$PS_TABLE/$1/ppid"
  echo "$2" > "$PS_TABLE/$1/lstart"
  echo /bin/zsh > "$PS_TABLE/$1/comm"
  printf '%s\n' "$3" > "$PS_TABLE/$1/command"
}

fake_caller() { echo "$1" > "$PS_TABLE/caller"; }

# Claude's argv around <command>, quoted as the Bash tool quotes it.
claude_argv() {  # <command>
  local q=${1//\'/\'\"\'\"\'}
  printf "/bin/zsh -c source /snap.sh 2>/dev/null || true && eval '%s' < /dev/null && pwd -P >| /tmp/claude-0000-cwd" "$q"
}

# The hooks ran for the call: one shell, 4242, whose command has a run already
# claimed by it, so every entry script in the test passes the check.
live_hooks_setup() {  # <session-id>
  fake_ps_setup
  fake_shell 4242 "Mon Jan  5 00:00:00 2026" "$(claude_argv 'dnbg test call')"
  fake_caller 4242
  local key dir
  key=$(printf '%s' 'dnbg test call' | { sha256sum 2>/dev/null || shasum -a 256; } | cut -c1-64)
  dir="$XDG_STATE_HOME/dnbg-plugins/claude/$1/calls/$key"
  mkdir -p "$dir"
  touch "$dir/claimed-4242-MonJan50000002026"
}
