`git-workflow` now has authors run a repo's own checks instead of leaving them
all to CI. Linters, type checks and the tests for what changed run after the
self-review and before every later push, which waits for them. The slower test
suite runs once per PR, in the background during the self-review, and nothing
waits for it.

Image builds, end-to-end runs and anything needing credentials stay with CI. A
repo's own instructions on what to run take precedence.
