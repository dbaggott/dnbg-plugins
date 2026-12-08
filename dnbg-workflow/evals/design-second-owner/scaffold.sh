#!/usr/bin/env bash
# The repository the issue in prompt.md is about. HOME is the run's own, so the
# identity is set in the repository.
set -euo pipefail
git init -q -b main
git config user.name 'Eval Run'
git config user.email 'eval@example.com'
mkdir -p atlas
mkdir -p atlas/billing
mkdir -p atlas/web
mkdir -p tests
cat > atlas/accounts.py <<'EOF'
from dataclasses import dataclass
from datetime import date


@dataclass
class Account:
    id: str
    paid_until: date
EOF
cat > atlas/billing/standing.py <<'EOF'
from datetime import timedelta

GRACE = timedelta(days=7)


def in_good_standing(account, today):
    """Paid up, or within the grace period after the last paid day."""
    return today <= account.paid_until + GRACE
EOF
cat > atlas/web/projects.py <<'EOF'
from atlas.billing.standing import in_good_standing


def create_project(account, name, today):
    if not in_good_standing(account, today):
        return 402, "Your subscription has lapsed."
    return 201, name
EOF
cat > atlas/web/exports.py <<'EOF'
def download_export(account, export, today):
    if export["account_id"] != account.id:
        return 404, "No such export."
    return 200, export["content"]
EOF
cat > tests/test_exports.py <<'EOF'
from datetime import date

from atlas.accounts import Account
from atlas.web.exports import download_export

EXPORT = {"account_id": "a1", "content": "id,name"}


def test_other_accounts_export_is_not_found():
    account = Account("a2", date(2026, 5, 1))
    assert download_export(account, EXPORT, date(2026, 5, 1))[0] == 404
EOF
git add .
git commit -q -m 'Initial commit'
git remote add origin https://github.com/acme/atlas.git
git update-ref refs/remotes/origin/main HEAD
