An agent fixing a bug now asks whether the bug points at a design problem before
patching it. Before the fix, it names the structural alternative, the class of
bug and its siblings, and whether the fix adds an exception, and it checks the
history for earlier bugs in the same area or a bug caused by an earlier fix.
Either signal makes a local patch presumed wrong. The answer goes in the commit
body or the reply to the finding, so a patch fix is visible.

This applies to bugs in behaviour that predates the branch (bug issues, your
reports, CI failing on untouched code) and to review findings, not to every test
that goes red while a branch is being written. A PR reviewer flags an in-scope
fix that carries no written answer.
