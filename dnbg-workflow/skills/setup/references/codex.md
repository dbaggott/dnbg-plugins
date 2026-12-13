# Setup: Codex's sandbox and hook trust

Part of the `setup` skill. Read this when `codex-sandbox` or `codex-trust` is
in the check's `open`, and act on those of the two that are, in that order.

## `codex-sandbox`

`state=open` means this command ran inside Codex's sandbox, where dnbg cannot
work: a command there cannot write `.git`, reach GitHub or keep dnbg's state,
and Codex's app server, which reads and grants hook trust, will not start. dnbg
on Codex runs with `--sandbox danger-full-access`, which runs commands as
Claude Code does, outside any sandbox and behind Codex's approval prompts.

Ask the user whether to make that Codex's default, and say what it changes:
every Codex session on this machine starts outside the sandbox, not only the
ones that use dnbg. On yes, run, asking Codex to run it outside the sandbox,
since the sandbox cannot write Codex's config:

```bash
"<skill-dir>/../../scripts/codex-config.sh" sandbox
```

It prints `result=OK`, or a `result=ERROR` line to show the user. On no, tell
them to start each dnbg session with `codex --sandbox danger-full-access`.
Either way, this session stays sandboxed: tell them to start a new one that way
and run the setup again there, and go to step 3 without walking `codex-trust`,
which reads `unknown` until then.

## `codex-trust`

`state=open` means Codex skips some of dnbg's hooks, silently: `untrusted=`
counts those it does not trust, `disabled=` those the user turned off.

When `untrusted=` is not 0, tell the user that Codex revokes the trust of every
hook whenever a dnbg plugin updates, since its trust covers every file of the
installed plugin, so this check reopens after each update. Then run:

```bash
"<skill-dir>/../../scripts/codex-config.sh" trust
```

It prints `result=OK trusted=<n>`, having written each hook's trust into Codex's
config as Codex's own trust prompt would, or a `result=ERROR` line to show the
user. Then tell the user to start a new session, so it runs with the trusted
hooks.
When `disabled=` is not 0, trusting does not turn those back on: tell the
user to, in Codex's `/hooks`.
