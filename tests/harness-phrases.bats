#!/usr/bin/env bats
#
# The phrase catalog and the client version behind lib-harness.sh: every key a
# shared script uses is answered by every shipped entry file and by the neutral
# fallback, no raw harness phrase is left in a shared script, and a port's own
# entry file is all it takes to change every caller's wording. Claude's own
# wording is pinned, as whole lines, in each caller's test file.

bats_require_minimum_version 1.5.0
load role-tree

ROOT="${BATS_TEST_DIRNAME}/.."
SCRIPTS="$ROOT/dnbg-workflow/scripts"
A=https://github.com/acme/a/pull/1

# What an entry file must define. Kept here rather than parsed from
# lib-harness.sh's header, so that prose is no parse contract.
CONTRACT="harness_install_patterns harness_session_id harness_root_session_id harness_claim_id harness_plugin_root harness_tool harness_hook_dispatched harness_agent_id
  harness_context_size harness_session_usage harness_call_shell harness_phrase_entry
  harness_client_version harness_client_floor"

# The keys passed to harness_phrase anywhere in a shared script or hook.
used_keys() {
  git -C "$ROOT" grep -hoE 'harness_phrase [a-z][a-z-]*' -- 'dnbg-*/scripts/*' 'dnbg-*/hooks/*' \
    | awk '{print $2}' | sort -u
}

shipped_harnesses() {
  local f
  for f in "$SCRIPTS"/harness/*.sh; do basename "$f" .sh; done
}

@test "every shipped entry file defines every function of the contract" {
  local h fn
  for h in $(shipped_harnesses); do
    for fn in $CONTRACT; do
      DNBG_HARNESS=$h run bash -c ". '$SCRIPTS/lib-harness.sh'; declare -F $fn"
      [ "$status" -eq 0 ] || { echo "harness/$h.sh does not define $fn"; false; }
    done
  done
}

@test "every key a shared script uses is answered by every shipped catalog and the neutral fallback" {
  local keys key h
  keys=$(used_keys)
  # The keys the callers use today, so a broken grep cannot pass by finding none.
  for key in handoff skill client-too-old client-update sandbox-git-config; do
    grep -qx "$key" <<<"$keys" || { echo "no caller uses $key: $keys"; false; }
  done
  for key in $keys; do
    for h in $(shipped_harnesses); do
      DNBG_HARNESS=$h run --separate-stderr bash -c ". '$SCRIPTS/lib-harness.sh'; harness_phrase_entry $key a b"
      [ "$status" -eq 0 ] && [ -n "$output" ] || { echo "harness/$h.sh has no '$key'"; false; }
    done
    run --separate-stderr bash -c ". '$SCRIPTS/lib-harness.sh'; harness_phrase_neutral $key a b"
    [ "$status" -eq 0 ] && [ -n "$output" ] || { echo "no neutral '$key'"; false; }
  done
}

@test "a key nobody answers prints nothing on stdout, names itself on stderr, and fails" {
  local h
  for h in $(shipped_harnesses) no-such-harness; do
    DNBG_HARNESS=$h run --separate-stderr bash -c ". '$SCRIPTS/lib-harness.sh'; harness_phrase no-such-key"
    [ "$status" -eq 1 ] && [ -z "$output" ]
    [[ "$stderr" == *"no-such-key"* ]]
  done
}

# Each allowed match names Claude Code without being a harness phrase:
ALLOWED=(
  # where R2's import reads from, which is Claude's settings on every harness
  "dnbg-workflow/scripts/options-admin.sh:copied from your Claude Code plugin settings"
  # the start of a GitHub comment the reviewer bot posts; matched, never printed
  "dnbg-workflow/scripts/reviewer-start.sh:Claude Code is acting as reviewer on this issue."
)

@test "no shared script or hook prints a raw harness phrase outside the catalogs" {
  local line file allowed ok bad=0
  while IFS= read -r line; do
    file=${line%%:*}
    ok=0
    for allowed in "${ALLOWED[@]}"; do
      [ "$file" = "${allowed%%:*}" ] && [[ "$line" == *"${allowed#*:}"* ]] && ok=1
    done
    [ "$ok" = 1 ] || { echo "raw harness phrase: $line"; bad=1; }
  done < <(git -C "$ROOT" grep -nE \
      '/clear([^a-zA-Z]|$)|/dnbg-[a-z-]+:|claude update|Claude Code|AskUserQuestion|PushNotification|SendMessage' \
      -- 'dnbg-*/scripts/*' 'dnbg-*/hooks/*' ':!dnbg-workflow/scripts/harness/*' \
      ':!dnbg-workflow/hooks/adapters/*' ':!dnbg-workflow/hooks/claude-hooks.json' ':!dnbg-comforts/*' \
    | grep -vE '^[^:]+:[0-9]+:[[:space:]]*#')
  [ "$bad" = 0 ]
}

@test "the client check's harness knowledge lives in the entry file alone" {
  run grep -nE 'claude-code|AI_AGENT|claude --version|_FLOOR=' \
    "$SCRIPTS/setup-check.sh" "$ROOT/dnbg-workflow/hooks/setup-nudge.sh"
  [ -z "$output" ] || { echo "$output"; false; }
  run grep -c 'claude update' "$ROOT/dnbg-workflow/skills/setup/references/environment.md"
  [ "$output" = 0 ]
}

# --- every caller, on a harness of the test's choosing ---------------------------
#
# A copy of the scripts and hooks (role-tree.bash), run with DNBG_HARNESS naming
# the harness. Each caller's line is printed as `<label>: <line>`.

setup() {
  make_role_tree
  stub_forge
  add_role author operator
  export HOME="$BATS_TEST_TMPDIR/home"; mkdir -p "$HOME"
  export CLAUDE_CONFIG_DIR="$HOME/.claude"
  unset CLAUDE_CODE_ENTRYPOINT NO_COLOR AI_AGENT XDG_DATA_HOME CLAUDE_PLUGIN_ROOT
}

# A port's entry file: different wording for every key, and a client below its
# floor unless FIXTURE_VERSION says otherwise.
add_fixture_harness() {
  cat > "$TREE/scripts/harness/fixture.sh" <<'EOF'
harness_session_id() { :; }
harness_phrase_entry() {
  case "${1:-}" in
    handoff) echo 'FIX hand off' ;;
    skill) echo "FIX skill $2${3:+ $3}" ;;
    client-too-old) echo "FIX too old, $2 over $3." ;;
    client-update) echo 'FIX update it.' ;;
    sandbox-git-config) echo 'FIX sandbox' ;;
    *) return 1 ;;
  esac
}
harness_client_version() { echo "${FIXTURE_VERSION:-1.0.0}"; }
harness_client_floor() { echo 2.0.0; }
EOF
}

# A shared .git/config this user cannot write, for the credential helper's
# sandbox hint.
locked_worktree() {
  export GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0
  git config --global user.name t; git config --global user.email t@example.com
  MAIN="$BATS_TEST_TMPDIR/repo"; WT="$BATS_TEST_TMPDIR/wt"
  git init -q "$MAIN"; git -C "$MAIN" commit -q --allow-empty -m init
  git -C "$MAIN" remote add origin https://github.com/acme/r.git
  git -C "$MAIN" worktree add -q "$WT" -b wt
}

callers() {  # <harness>
  local h=$1 out file="$XDG_CONFIG_HOME/dnbg-plugins/config.json"
  export DNBG_HARNESS=$h

  out=$(DNBG_REVIEWER_APP_ID=42 DNBG_REVIEWER_SLUG=rev-bot "$TREE/scripts/reviewer-start.sh" --pr=$A --starts=agent --handoff)
  echo "handoff-agent: $(sed -n 2p <<<"$out")"
  out=$(DNBG_REVIEWER_APP_ID=42 DNBG_REVIEWER_SLUG=rev-bot "$TREE/scripts/reviewer-start.sh" --pr=$A --starts=operator --handoff)
  echo "handoff-operator: $(sed -n 2p <<<"$out")"

  echo "check: $(grep '^check=client ' <<<"$("$TREE/scripts/setup-check.sh")")"
  echo "nudge: $(jq -r .systemMessage <<<"$("$TREE/hooks/setup-nudge.sh")")"
  echo "nudge-setup: $(FIXTURE_VERSION=3.0.0 "$TREE/hooks/setup-nudge.sh" | jq -r .systemMessage)"

  echo "payload-owners: $(DNBG_WORKFLOW_OWNERS='bad owner!' "$TREE/hooks/rules-payload.sh" | grep '^\*\*No repo is covered\*\*')"

  mkdir -p "$CLAUDE_CONFIG_DIR"
  jq -n '{pluginConfigs: {"dnbg-workflow@dnbg": {options: {owners: "acme"}}}}' > "$CLAUDE_CONFIG_DIR/settings.json"
  echo "import: $(bash -c ". '$TREE/scripts/options-admin.sh'; session_start_notices")"
  echo '{"dnbg-workflow": {"owners": "acme",}}' > "$file"
  echo "warning: $(bash -c ". '$TREE/scripts/options-admin.sh'; session_start_notices")"
  echo "payload-file: $("$TREE/hooks/rules-payload.sh" | grep '^repo\. Fix it')"
  rm "$file"

  locked_worktree
  chmod a-w "$MAIN/.git"
  out=$("$TREE/scripts/git-credential-as-role.sh" --install author "$WT" 2>&1 >/dev/null)
  chmod u+w "$MAIN/.git"
  echo "sandbox: $(sed -n 2p <<<"$out")"
}

# Every caller's line, with the given phrases and client line.
expected() {  # <handoff> <skill> <skill-md> <check-line> <nudge> <sandbox>
  local file="$XDG_CONFIG_HOME/dnbg-plugins/config.json"
  cat <<EOF
handoff-agent: **Your move:** $1, then paste the prompt below. The fresh session starts the reviewer and answers its rounds.
handoff-operator: **Your move:** if no reviewer is already on this PR, start one in a **new** session: \`review $A\`. Then $1, and paste the prompt below.
check: $4
nudge: $5
nudge-setup: NOTICE: Run $2 to finish configuration.
payload-owners: **No repo is covered** until \`owners\` is set again with $3.
import: NOTICE: dnbg's settings now live in $file, copied from your Claude Code plugin settings. Change them there or with $2.
warning: WARNING: dnbg could not read its settings file $file, which must be a JSON object with a section per plugin, so every dnbg-workflow setting in it is ignored, and no repo it names is covered. Fix it, or remove it and run $2.
payload-file: repo. Fix it, or set the options again with $3 once it is
sandbox: A sandbox is a likely cause: $6. If so, run this call outside the sandbox.
EOF
}

@test "a port's entry file alone changes every caller's wording and the client check" {
  add_fixture_harness
  run callers fixture
  [ "$status" -eq 0 ]
  diff <(expected 'FIX hand off' 'FIX skill dnbg-workflow:setup' 'FIX skill dnbg-workflow:setup md' \
          'check=client state=below harness=fixture version=1.0.0 floor=2.0.0 update=FIX update it.' \
          'NOTICE: FIX too old, 2.0.0 over 1.0.0.' 'FIX sandbox') <(printf '%s\n' "$output")
  [[ "$output" != *'/clear'* && "$output" != *'/dnbg-workflow:setup'* && "$output" != *'claude update'* ]]
  run env DNBG_HARNESS=fixture "$TREE/scripts/setup-check.sh"
  [[ "${lines[${#lines[@]}-1]}" == "result=OK setup=incomplete open=client,"* ]]

  # Nothing but the fixture was added to the copy.
  local f
  while IFS= read -r f; do
    cmp -s "$TREE/$f" "$ROLE_ROOT/$f" || { echo "changed: $f"; false; }
  done < <(cd "$TREE" && find scripts hooks -type f ! -path scripts/harness/fixture.sh)
}

@test "a harness with no entry file gets the neutral wording, and an unknown client" {
  run callers no-entry-file
  [ "$status" -eq 0 ]
  diff <(expected 'open a fresh session' 'the dnbg-workflow:setup skill' 'the `dnbg-workflow:setup` skill' \
          'check=client state=unknown harness=no-entry-file version=unknown floor=unknown' \
          'NOTICE: Run the dnbg-workflow:setup skill to finish configuration.' \
          "this harness's sandbox may refuse a write to a .git/config, or any write outside the directories it allows") \
       <(printf '%s\n' "$output")
  # The client is never below there, so the notice for it is the phrase alone.
  DNBG_HARNESS=no-entry-file run bash -c ". '$TREE/scripts/lib-harness.sh'; harness_phrase client-too-old 2.0.0 1.0.0; harness_phrase client-update"
  [ "$output" = $'dnbg needs version 2.0.0 or newer of this harness, and this is 1.0.0.\nUpdate this harness to the floor version or newer.' ]
}

@test "a key an entry file does not answer prints nothing and fails" {
  add_fixture_harness
  DNBG_HARNESS=fixture run --separate-stderr bash -c ". '$TREE/scripts/lib-harness.sh'; harness_phrase not-in-fixture"
  [ "$status" -eq 1 ] && [ -z "$output" ]
  [[ "$stderr" == *"not-in-fixture"* ]]
}
