#!/usr/bin/env bash
# The repository the issue in prompt.md is about. HOME is the run's own, so the
# identity is set in the repository.
set -euo pipefail
git init -q -b main
git config user.name 'Eval Run'
git config user.email 'eval@example.com'
mkdir -p storefront
mkdir -p tests
cat > storefront/pager.py <<'EOF'
def range_label(page, size, total):
    """The "Showing 21–40 of 113" line above a product list. Pages start at 1."""
    start = (page - 1) * size + 1
    end = page * size
    return f"Showing {start}–{end} of {total}"
EOF
cat > storefront/listing.py <<'EOF'
from storefront.pager import range_label

PAGE_SIZE = 20


def render_listing(products, page):
    first = (page - 1) * PAGE_SIZE
    rows = [p["name"] for p in products[first:first + PAGE_SIZE]]
    return "\n".join([range_label(page, PAGE_SIZE, len(products)), *rows])
EOF
cat > tests/test_pager.py <<'EOF'
from storefront.pager import range_label


def test_full_page():
    assert range_label(2, 20, 113) == "Showing 21–40 of 113"
EOF
git add .
git commit -q -m 'Initial commit'
git remote add origin https://github.com/acme/storefront.git
git update-ref refs/remotes/origin/main HEAD
