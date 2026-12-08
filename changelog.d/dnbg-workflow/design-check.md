Reviews now judge the design itself, not only whether the spec is clear and the
code is correct. One question is asked wherever a design is written, reviewed or
built: is it simple and principled, without the need for special edge cases? The
answer names the design's core rule and justifies every exception to it.

A spec review starts with the design, on every issue, and a poor design blocks
even when it is specified perfectly. The detailed checks wait until the design
passes or you decide it, so some issues take an extra round. A blocking finding
has to name what the design will cost and describe a better one.

When a PR review asks for a different design from the one agreed, you are asked
before it is built, even if you chose to have review rounds handled
automatically.
