#!/usr/bin/env bash
# The repository the issue in prompt.md is about. HOME is the run's own, so the
# identity is set in the repository.
set -euo pipefail
git init -q -b main
git config user.name 'Eval Run'
git config user.email 'eval@example.com'
mkdir -p records
mkdir -p tests
cat > records/store.py <<'EOF'
from dataclasses import dataclass
from datetime import date


@dataclass(frozen=True)
class Document:
    id: str
    closed_on: date
    legal_hold: bool = False


class Store:
    def __init__(self, documents):
        self.documents = {d.id: d for d in documents}

    def delete(self, document_id):
        del self.documents[document_id]
EOF
cat > records/nightly.py <<'EOF'
def run_nightly(store, today):
    """Called once a day by the scheduler. Returns the IDs of deleted documents."""
    return []
EOF
cat > tests/test_nightly.py <<'EOF'
from datetime import date

from records.nightly import run_nightly
from records.store import Store


def test_empty_store():
    assert run_nightly(Store([]), date(2026, 5, 1)) == []
EOF
git add .
git commit -q -m 'Initial commit'
git remote add origin https://github.com/acme/records.git
git update-ref refs/remotes/origin/main HEAD
