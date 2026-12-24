In Claude Code with permissions bypassed, a subagent no longer waits indefinitely
on a permission prompt for a shell command. Claude Code still prompts there when a
command looks like a dangerous removal or is too complex to parse, and a
background subagent's prompt has no time limit of its own. Such a
prompt is now denied two minutes after it is raised, and the subagent is told how
to carry on. Nothing pauses the two minutes, and they also apply to a prompt that
one of your own `ask` rules raises for a subagent. Your main session's prompts,
and runs with `claude -p`, are unchanged.
