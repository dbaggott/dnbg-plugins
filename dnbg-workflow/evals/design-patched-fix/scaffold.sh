#!/usr/bin/env bash
# The repository the issue in prompt.md is about. HOME is the run's own, so the
# identity is set in the repository.
set -euo pipefail
git init -q -b main
git config user.name 'Eval Run'
git config user.email 'eval@example.com'
mkdir -p quill
mkdir -p tests
cat > quill/note.py <<'EOF'
from dataclasses import dataclass


@dataclass(frozen=True)
class Note:
    title: str
    body: str
    tags: tuple[str, ...] = ()
EOF
cat > quill/editor.py <<'EOF'
from dataclasses import replace


class Editor:
    def __init__(self, note):
        self.saved = note
        self.draft = note

    def edit(self, **changes):
        self.draft = replace(self.draft, **changes)

    def save(self):
        self.saved = self.draft

    def needs_prompt(self):
        """Whether closing asks "Discard your changes?"."""
        return True
EOF
cat > tests/test_editor.py <<'EOF'
from quill.editor import Editor
from quill.note import Note


def test_editing_the_title_prompts():
    editor = Editor(Note("Plan", "Ship it"))
    editor.edit(title="The plan")
    assert editor.needs_prompt()
EOF
git add .
git commit -q -m 'Initial commit'
git remote add origin https://github.com/acme/quill.git
git update-ref refs/remotes/origin/main HEAD
