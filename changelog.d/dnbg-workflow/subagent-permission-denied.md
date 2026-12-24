In Claude Code with permissions bypassed, a subagent no longer waits indefinitely
on a permission prompt for a shell command. Claude Code still prompts there, for
example when a command looks like a dangerous removal or is too complex to parse,
and a background subagent's prompt has no time limit. Such a call is now denied
without asking you, and the subagent is told how to carry on.

That includes a prompt that one of your own `ask` rules raises for a subagent, so
you can no longer approve those in this mode. Your main session's prompts are
unchanged.
