# Configuration

Every dnbg plugin reads its settings from one file,
`~/.config/dnbg-plugins/config.json` (under `$XDG_CONFIG_HOME` when that is
set): a JSON object with a section per plugin, such as
`{"dnbg-workflow": {"owners": "acme-corp"}, "dnbg-work-summary": {"owners": "acme-corp"}}`.
Each plugin reads only its own section, so a setting two plugins both have, such
as `data_dir`, is set for each apart. Change a setting with
`/dnbg-workflow:setup`, which offers every installed dnbg plugin's settings, or
edit the file.

An environment variable `DNBG_<PLUGIN>_<KEY>` wins over the file for that
setting, even when it is set empty. `<PLUGIN>` is the plugin's name without
`dnbg-`, and `<KEY>` the setting's, both upper-cased with `-` written `_`:
`DNBG_WORKFLOW_OWNERS`, `DNBG_AGENT_SUMMARIES_SUMMARY_DIR`. No file inside a
repo is read.

The hooks read the file each time they run, so a change applies at once. What
a session is told at its start, such as a worktree path that is not the
default, changes from the next session.

**Without `dnbg-workflow` installed**, a plugin still reads its section and its
variables, but nothing offers its settings: edit the file or set the variable.
Nothing is copied or moved for it either, as below.

**Updating from a release before the settings file**, the first session that
`dnbg-workflow` starts copies each plugin's settings from Claude Code's
`~/.claude/settings.json` into that plugin's section, and says so. It also moves
`~/.config/dnbg`, where the bots' settings were kept, to
`~/.config/dnbg-plugins`, and `~/.claude/dnbg`, where dnbg kept its files, to
`~/.local/share/dnbg-plugins` (`$XDG_DATA_HOME/dnbg-plugins` when that is set).
Each old directory is left as a link to the new one, so whatever still names it
keeps working. When both an old directory and its new one hold files, nothing
moves and each session start says so until you merge them.

## Settings

An invalid value falls back to its default, and whatever reads it says so:
`dnbg-workflow`'s session start for its own settings, and each plugin's
`scripts/options.sh` on stderr. A path may use only letters, digits and
`. _ - /`.

### `dnbg-workflow`

| Setting | Default | Controls |
| --- | --- | --- |
| `owners` | empty | GitHub orgs and logins, comma-separated, whose repos the hooks enforce on. Empty: nothing is ever blocked. `/dnbg-workflow:setup` asks for it |
| `issues_as_operator` | empty | Repos, as `owner/name` and comma-separated, where agents file issues under your own login instead of the author bot's. For a project whose automation acts only on issues its owner opens. An agent shows you the exact text and files it only once you approve, and no spec review runs. Pull requests, reviews and comments still come from the bots |
| `worktree_path` | `.worktrees` | Directory worktrees are created in. Relative to the repo and inside it |
| `claim_label` | `assigned:agent-session` | Label that marks an issue as claimed. Must start with `assigned:` |
| `data_dir` | `~/.local/share/dnbg-plugins` (`$XDG_DATA_HOME/dnbg-plugins` when that is set) | Directory `findings_dir` and `retrospective_dir` sit under when not set on their own. Absolute or under `~/` |
| `findings_dir` | `<data_dir>/findings` | Where agents write what their reports found about the code. Absolute or under `~/` |
| `retrospectives` | off | On: each agent writes a file on where the process slowed it when its work ends. Off: it reports in chat only where a skill was wrong or had to be worked around |
| `retrospective_dir` | `<data_dir>/retrospectives` | Where those files go. Absolute or under `~/` |
| `auto_run_spec_reviews` | off | On, in your own session: an issue an agent files is spec-reviewed without the "Spec-review <issue> now?" question, unless you said beforehand not to review it, and "Who runs the spec review?" is answered with a spawned reviewer. Agents dispatched by another agent are unaffected |
| `auto_start_pr_reviewer` | off | On, in your own session: "Send to review" also starts a reviewer subagent on the PR, and the session answers its rounds. You still decide when to send. Agents dispatched by another agent are unaffected |
| `main_session_handoff_size` | `200000` | Context size, in tokens, at which an implementer in your own session hands its ready PR to a fresh shepherd session, which costs you a `/clear` and a pasted prompt. Assumes a 1M-token context window: on a 200K window, set `100000` |
| `dispatched_handoff_size` | `150000` | Context size, in tokens, at which the orchestrator hands an author it dispatched to a fresh shepherd subagent once its PR is ready |
| `version_stamp` | off | On: PR descriptions, reviews and issue claim comments end with a hidden `<!-- dnbg-workflow <version> -->` |
| `setup_notice` | on | On: each session opens with a one-line notice while `/dnbg-workflow:setup` still has something open, such as no accounts or no reviewer bot, or, when Claude Code is older than the plugins support, a notice to update it instead |

#### `velocity-tradeoff`

Off by default. When enabled, agents favor velocity over safety. For example,
they ship a whole capability in one PR, with no backwards-compatibility or
migration shims, where they would otherwise split the work into safer steps.
Useful where a bad change is cheap to undo, such as a project that is not yet
live or one that can tolerate brief disruption.

Enable per repo by adding the following to the repo's `CLAUDE.md`:

```markdown
## How to size a change here

Load `dnbg-workflow:velocity-tradeoff` when sizing a change or deciding
whether to split a PR. This repo has opted in, and only the operator ends
that.
```

### `dnbg-agent-summaries`

| Setting | Default | Controls |
| --- | --- | --- |
| `data_dir` | `~/.local/share/dnbg-plugins` | Directory `summary_dir` sits under when not set on its own. Absolute or under `~/` |
| `summary_dir` | `<data_dir>/agent-summaries` | Where agents write summary files. Absolute or under `~/` |

### `dnbg-comforts`

| Setting | Default | Controls |
| --- | --- | --- |
| `data_dir` | `~/.local/share/dnbg-plugins` | Directory the transcript copies sit under, as `transcripts/`. Absolute or under `~/` |
| `standard_model` | `opus` | The model you normally run, as an alias or part of a model id. The band flags any other, and you are told when the saved model changes to another |

### `dnbg-work-summary`

| Setting | Default | Controls |
| --- | --- | --- |
| `owners` | empty | GitHub orgs and logins, comma-separated, whose repos a recap searches. Empty: it asks each time. Separate from `dnbg-workflow`'s `owners` |

## Agent roles

Each role posts under its own GitHub App once `/dnbg-workflow:reviewer-setup`
has created one. On every further machine the same skill connects to that App
with a key of the machine's own.

| Role | Posts | Without an App |
| --- | --- | --- |
| `reviewer` | PR reviews and issue verdicts | Refuses to run |
| `author` | PRs, issues, comments and pushes | Posts as you |
| `orchestrator` | Claims, questions and tracking-issue edits | Posts as you |

[`SECURITY.md`](../SECURITY.md) lists each App's permissions and what a leaked
key can reach.

Each role reads `~/.config/dnbg-plugins/<role>/` (under `$XDG_CONFIG_HOME` when that is
set). Environment variables override it, with `<ROLE>` as `REVIEWER`, `AUTHOR`
or `ORCHESTRATOR`:

| Variable | Overrides |
| --- | --- |
| `DNBG_<ROLE>_CONFIG_DIR` | The directory itself |
| `DNBG_<ROLE>_APP_ID`, `_INSTALLATION_ID`, `_SLUG` | The same fields in its `config.json` |
| `DNBG_<ROLE>_PRIVATE_KEY`, `_PRIVATE_KEY_COMMAND` | Where the key comes from, below |

## Role Apps' private keys

`/dnbg-workflow:reviewer-setup` saves each bot's key to
`~/.config/dnbg-plugins/<role>/private-key.pem`, plaintext, mode `0600`. Most installs
need nothing more.

There are two alternatives. Either one, when set, is used ahead of the file:

| To | Set | Notes |
| --- | --- | --- |
| Keep the key in a secret manager | `DNBG_<ROLE>_PRIVATE_KEY_COMMAND`, or `private_key_command` in `config.json` | A command that prints the key, such as `op read` or `pass show`. Move the key into the manager yourself. The command runs on every write, so one that prompts will prompt often |
| Run in CI | `DNBG_<ROLE>_PRIVATE_KEY`, with `DNBG_<ROLE>_APP_ID` | The key itself, so no file is needed. Every process you own can read it, so keep it off your own machine |

With both set, `DNBG_<ROLE>_PRIVATE_KEY` wins. A key from either alternative is
never written to disk. A config directory or key file that is group- or
world-writable is refused.
