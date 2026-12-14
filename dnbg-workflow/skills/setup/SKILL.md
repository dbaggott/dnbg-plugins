---
name: setup
description: Show how a dnbg-workflow install is set up, after walking the user through only what it still needs — which repos the workflow applies to, the reviewer bot, a missing tool or `gh` login. Load when asked to set up dnbg or the dnbg plugins, check or show the dnbg setup, say what is left to set up, finish setup or finish configuration, or change which repos dnbg-workflow applies to. Run it again at any time; it re-reads the state and keeps no progress of its own. Skip for creating or repairing a role's GitHub App when that is all that was asked, which is `reviewer-setup`.
---

# Setup

`<skill-dir>` is the **Base directory** announced when this skill loads.

On opencode, read `references/opencode.md` before step 3.

## 1. Read the state

First record this install's scripts as dnbg-inbox's merge performer, so the
record follows the version now installed. Keep the `result=` line it prints
for step 3:

```bash
"<skill-dir>/../../scripts/record-merge-performer.sh"
```

Then read the state:

```bash
"<skill-dir>/../../scripts/setup-check.sh"
```

It prints one `check=<name> state=<state> …` line per check, then
`result=OK setup=<complete|incomplete> open=<check,…|none>`. On
`result=ERROR reason=bad-args` the command was altered: run it again as written.

## 2. Walk what is open

Asked to change which repos the workflow applies to, or invoked with `owners`,
read `references/owners.md` and walk it whether or not `owners` is open, then go
to step 3.

Asked to change any other setting, of this plugin or of another dnbg plugin a
`check=plugin-options` line names, set it in that plugin's section, then go to
step 3. The settings and their keys are the tables in
https://github.com/dbaggott/dnbg-plugins/blob/main/docs/configuration.md:

```bash
"<skill-dir>/../../scripts/options-admin.sh" set <plugin> <key> '<value>'
```

When it fails, or prints a warning, show the user what it printed and go to
step 3.

Otherwise, at `setup=complete`, ask nothing and go to step 3.

Otherwise take the checks `open` names, in the order it lists them, one at a
time. Go from one check's question straight to the next: no message in between
confirming what was just done or introducing what comes next, since step 3's
list carries all of it. Each has one reference. Read a reference only when
its check is in `open`:

| In `open` | Read |
| --- | --- |
| `tools`, `gh-auth` or `client` | `references/environment.md` |
| `owners` | `references/owners.md` |
| `roles` | `references/roles.md` |
| `codex-sandbox` or `codex-trust` | `references/codex.md` |

The user may stop at any check. Go to step 3 with whatever is left.

## 3. Show the setup

If you walked any check or set anything, run `setup-check.sh` again and read
`open` from the new result.

Then show the whole setup in this shape, a line each, with nothing said about
it before or between:

> **Your dnbg-workflow setup**
>
> - ❌ **Tools:** `<tool>` and `<tool>` are missing. Install them, then run
>   `/dnbg-workflow:setup` again.
> - ❌ **gh login:** not logged in. Type `! gh auth login`, then run
>   `/dnbg-workflow:setup` again.
> - ❌ **Claude Code:** `<version>`, older than `<floor>`. Update it, then run
>   `/dnbg-workflow:setup` again.
> - ❌ **Codex sandbox:** this session runs in Codex's sandbox, where dnbg
>   cannot work. Start Codex with `--sandbox danger-full-access`, then run the
>   setup again.
> - ❌ **Codex hooks:** Codex skips `<n>` of dnbg's hooks. Run the setup
>   again, then start a new session.
> - ✅ **Accounts:** `<account>` and `<account>`. Change with
>   `/dnbg-workflow:setup owners`. *(or: ❌ none, so the workflow applies to no
>   repo. Set them with `/dnbg-workflow:setup owners`.)*
> - ✅ **Reviewer bot:** set up. *(or: ❌ not set up, so no review can run. Say
>   "create the reviewer bot".)*
> - ✅ **Author bot:** set up. *(or: ➖ posts as you. Say "create the author
>   bot" to give it its own identity.)*
> - ✅ **Retrospectives:** on. Change with `/dnbg-workflow:setup`.
>   *(or: ➖ off. On, every agent role writes a file on where the process slowed
>   it down. Change with `/dnbg-workflow:setup`.)*
> - ✅ **Version stamp:** on. Change with `/dnbg-workflow:setup`.
>   *(or: ➖ off. On, PRs, reviews and issue claims carry a hidden comment
>   naming the plugin version. Change with `/dnbg-workflow:setup`.)*
> - ✅ **Spec reviews without asking:** on. Change with
>   `/dnbg-workflow:setup`. *(or: ➖ off. On, an issue an agent
>   files is spec-reviewed without asking you first. Change with
>   `/dnbg-workflow:setup`.)*
> - ✅ **PR reviewer started for you:** on. Change with
>   `/dnbg-workflow:setup`. *(or: ➖ off. On, sending a PR to review
>   also starts its reviewer, without asking who starts it. Change with
>   `/dnbg-workflow:setup`.)*
> - ✅ **Handoff sizes:** `<tokens>` in your own session, `<tokens>` for
>   orchestrated authors. A ready PR goes to a fresh session at that size.
>   Change with `/dnbg-workflow:setup`.
> - ✅ **Summary files:** `<path>`. Change with `/dnbg-workflow:setup`.
> - ✅ **Recap accounts:** `<account>` and `<account>`. Change with
>   `/dnbg-workflow:setup`. *(or: ➖ none, so each recap asks which to search.
>   Set them with `/dnbg-workflow:setup`.)*
> - ✅ **Standard model:** `<model>`. Change with `/dnbg-workflow:setup`.
> - ✅ **Auto-update:** on. *(or: ➖ recommended. Turn it on with `/plugin`,
>   then **Marketplaces**, **`<marketplace>`**, **Enable auto-update**.)*
> - ✅ **Inbox merges:** dnbg-inbox runs the merge scripts in `<dir>`.
>   *(or: ❌ dnbg-inbox can't find the merge scripts: `<why>`.)*
> - ✅ **Incomplete setup notice:** on. Turn it off with
>   `/dnbg-workflow:setup`. *(or: ➖ off. Turn it on with
>   `/dnbg-workflow:setup`.)*
>
> More settings and details:
> https://github.com/dbaggott/dnbg-plugins/blob/main/docs/configuration.md

Every ❌ line comes first, then the rest, each group in the order above. Which
lines there are, and what each says:

- **Tools**, **gh login** and **Claude Code** each appear only while its check,
  `tools`, `gh-auth` or `client`, is in `open`; on another harness the client
  line names that harness.
- **Codex sandbox** and **Codex hooks** each appear only while its check,
  `codex-sandbox` or `codex-trust`, is in `open`, `<n>` being the sum of the
  trust line's `untrusted=` and `disabled=`.
- **Accounts** is the list set during this run, else `value=` on the
  `check=owners` line. Where `references/owners.md` left a value unsaved, the
  line is the ❌ it gives.
- **A bot line for every role** on the `check=roles` line: ✅ in `configured=`,
  ❌ in `unconfigured=`, ➖ in `fallback=`, each worded as the reviewer's or the
  author's line above. At `state=unknown` there is one line in their place,
  "❌ **Bots:** can't be checked until `jq` is installed.", and at
  `state=error` one "❌ **Bots:**" line saying what `references/roles.md` says
  of its `reason=`.
- **Retrospectives**, **Version stamp**, **Spec reviews without asking** and
  **PR reviewer started for you** take their state from their checks.
- **Handoff sizes** takes its two values from the `value=` on the
  `check=main-session-handoff-size` and `check=dispatched-handoff-size` lines.
- **Auto-update** takes its state from the `check=auto-update` line: ✅ at
  `on`, and the ➖ wording at `off` and `unknown`, where `<marketplace>` is the
  line's `marketplace=`, else `dnbg`.
- **Summary files**, **Recap accounts** and **Standard model** each appear
  when a `check=plugin-options` line for `dnbg-agent-summaries`,
  `dnbg-work-summary` and `dnbg-comforts` respectively reads `state=ok`, from
  its `values=`: `summary_dir`, `owners` and `standard_model`.
- **Inbox merges** takes its state from the `check=merge-performer` line: ✅
  at `ok`, with `<dir>` its `performer=`, and the ❌ wording at `missing` and
  `broken`, where `<why>` names the record file, `record=`, and the `reason=`
  the record script refused with, if it did. At `unknown` it is "❌ **Inbox
  merges:** can't be checked until `jq` is installed."
- **Incomplete setup notice** appears only while `open` names a check, with its
  state from the `check=setup-notice` line.

Name each by the words above, never by its option's key. Asked for a bot, read
`references/roles.md` and ask its questions for the roles named.

When step 1's first result read `setup=incomplete` and nothing is open now,
the welcome follows the list:

> **Welcome to dnbg-workflow.** You're ready to go!
>
> Try it: open a session in one of your repos and ask for a change. You'll
> get a worktree, a draft PR and an offer to send it to review.
>
> For something bigger: *I want to plan out `<the work>`. File an issue for
> it.*
