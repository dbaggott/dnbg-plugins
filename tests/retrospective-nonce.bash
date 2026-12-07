# Shared by the tests of the scripts that print write-retrospective.sh's prompt
# under `── retrospective ──`.

# <output> -> 0 when the script the section names writes a file whose usage
# reads OK, given the section's nonce and a transcript that holds <output>, as
# the transcript holds an earlier Bash call's
accepts_printed_nonce() {
  local id=0b6c1e1a-1111-4222-8333-444455556666 fixture="$BATS_TEST_DIRNAME/fixtures/session-usage"
  local section nonce script result dir="$BATS_TEST_TMPDIR/nonce"
  section=$(printf '%s\n' "$1" | sed -n '/^── retrospective ──$/,$p')
  nonce=$(printf '%s\n' "$section" | grep -E '^usage-[0-9a-f]{16}$')
  script=$(printf '%s\n' "$section" | sed -n 's/^script=//p')
  mkdir -p "$dir/projects/p/$id"
  cp "$fixture/main.jsonl" "$dir/projects/p/$id.jsonl"
  cp -R "$fixture/subagents" "$dir/projects/p/$id/subagents"
  jq -cn --arg o "$1" '{type: "user", message: {role: "user", content: [{type: "tool_result", content: $o}]}}' \
    >> "$dir/projects/p/$id/subagents/agent-a203bc81e0c8339ce.jsonl"
  printf '## %s\n\nNothing.\n\n' 'Slowed or blocked' 'Skill wrong or missing' 'Worked around' \
    'Wished to ask' 'Read but not used' > "$dir/body.md"
  result=$(env CLAUDE_CONFIG_DIR="$dir" CLAUDE_CODE_SESSION_ID="$id" "$script" "$nonce" \
    --role=author --issue=https://github.com/acme/r/issues/1 --body="$dir/body.md" --root="$dir/out")
  [[ $result == "result=OK path=$dir/out/acme/r/"*" usage=OK usage_comment=none" ]] || {
    echo "$result"; return 1; }
}
