`orchestrate` no longer asks about an issue's operator steps before dispatching
its author. It prints each step with when the work needs it, then has the author
stop at each step when the work reaches it and asks you then: **Done** lets the
author continue, **Not yet** keeps it stopped until you say the step is done.
Only a step needed before the author's first action is still asked before
dispatch.
