#!/usr/bin/env bash
# Record a real opencode session, and every session dispatched under it, from
# opencode's own store as the fixture for opencode's context-size and usage
# readers (harness/opencode.sh).
#
#   capture-opencode-store.sh <session-id>
#
# Writes tests/fixtures/opencode/store.sql: a comment naming the opencode
# version and date, the real `session_v2` and `session_message` table
# definitions, and the rows for the session tree, scrubbed to what the readers
# read: on a session, its id, parent, agent and token columns, with every text
# column a placeholder; on a message, its session, type and order, and for an
# assistant message only `agent` and `tokens` of its data. So no prompt, path
# or tool output is committed. Re-take it after an opencode upgrade: the store
# is internal, and a fixture written by hand would match the readers rather
# than the store. The counts tests/lib-harness-opencode.bats pins come from it.
set -euo pipefail

SID=${1:?usage: capture-opencode-store.sh <session-id>}
[[ $SID =~ ^[A-Za-z0-9_]+$ ]] || { echo "not a session id: $SID" >&2; exit 2; }
DB="${XDG_DATA_HOME:-$HOME/.local/share}/opencode/opencode.db"
OUT="$(cd "$(dirname "$0")" && pwd)/opencode/store.sql"
mkdir -p "$(dirname "$OUT")"
q() { sqlite3 -readonly "file:$DB?mode=ro" "$@"; }

TREE="with recursive t(id) as (select '$SID' union all
  select s.id from session_v2 s join t on s.parent_id = t.id) select id from t"

{
  echo "-- opencode $(opencode --version 2>/dev/null | head -n 1), captured $(date -u +%F)"
  q ".schema session_v2" | sed 's/^CREATE TABLE/CREATE TABLE IF NOT EXISTS/;/^CREATE INDEX/d;/CONSTRAINT/d' \
    | sed -e ':a' -e 'N' -e '$!ba' -e 's/,\n *);/\n);/'
  q ".schema session_message" | sed 's/^CREATE TABLE/CREATE TABLE IF NOT EXISTS/;/^CREATE INDEX/d;/^CREATE UNIQUE INDEX/d;/CONSTRAINT/d' \
    | sed -e ':a' -e 'N' -e '$!ba' -e 's/,\n *);/\n);/'
  q "select format('INSERT INTO session_v2 (id, project_id, parent_id, slug, directory, version, agent,
      tokens_input, tokens_output, tokens_reasoning, tokens_cache_read, tokens_cache_write, time_created, time_updated)
      VALUES (%Q, ''p'', %Q, ''s'', ''/d'', ''v'', %Q, %d, %d, %d, %d, %d, 0, 0);',
      id, parent_id, agent, tokens_input, tokens_output, tokens_reasoning, tokens_cache_read, tokens_cache_write)
    from session_v2 where id in ($TREE) order by time_created;"
  q "select format('INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES (%Q, %Q, %Q, %d, 0, 0, %Q);', id, session_id, type, seq,
      case when type = 'assistant'
        then json_object('agent', json_extract(data, '$.agent'), 'tokens', json_extract(data, '$.tokens'))
        else '{}' end)
    from session_message where session_id in ($TREE) order by session_id, seq;"
} > "$OUT"
echo "wrote $OUT"
