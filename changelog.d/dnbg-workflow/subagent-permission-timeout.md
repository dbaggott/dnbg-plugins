In Claude Code with permissions bypassed, a subagent no longer waits indefinitely
on a permission prompt for a shell command. Claude Code still prompts there when a
command looks like a dangerous removal or is too complex to parse, and a
background subagent's prompt has no time limit of its own. You now have two
minutes to answer it. After that the command is denied, and the subagent is told
to simplify it and carry on. Your main session's prompts are unchanged.
