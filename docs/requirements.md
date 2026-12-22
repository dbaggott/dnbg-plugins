# Requirements

## Harness floors

| Harness | Minimum version |
| --- | --- |
| Claude Code | v2.1.207 |
| Google Antigravity CLI (`agy`) | v1.5.30 |
| opencode | v2.5.1 |
| OpenAI Codex CLI | v0.177.3 |

## Claude Code

**Claude Code v2.1.207 or newer.** Each plugin states its floor in its
manifest's `engines`, which Claude Code enforces from v2.1.323. An older client
ignores that field and installs anyway, so `dnbg-workflow` reads the running
version at session start and, below the floor, tells you to run `claude update`.
Verified working on v2.1.226. ([Where the floor comes
from](maintainers.md#where-the-version-floor-comes-from), if you need it.)

`dnbg-comforts` needs **v2.1.299 or newer**: it runs as a hooks module, and an
older client refuses to load it, so none of the comforts appear.
Its transcript copy runs `mkdir` and `cp`, so on Windows outside Git Bash it
fails, says so in a toast, and the compaction goes ahead.

`orchestrate`'s author and reviewer keep a 1-hour prompt cache only on a client
that reads the experimental `cacheTtl` agent option, verified on v2.1.300. An
older client runs them on the 5-minute cache, without any error.

## opencode

**opencode v2.5.1 or newer**, the first version with the plugin API the
package uses. Below it, `dnbg-workflow` tells you at session start to run
`opencode upgrade`.

The context-size and usage readers read opencode's own store with `sqlite3`.
Without it every size reads `UNKNOWN`, so a size-based handoff fires at once,
and a dispatched author cannot find its dispatcher, so it reads the
orchestrator's claim on the issue as another session's and stops.

## Command-line tools

Not all of them are needed for all of it — the first two
are what the enforcement hooks run on, and the last three only matter if you set
up an App for any agent role:

| Tool | Needed for | Without it |
| --- | --- | --- |
| `jq` | Both enforcement hooks parse their stdin payload with it; the role-fallback notice reads role configuration with it | **Enforcement is off**, and the role-fallback notice prints nothing. Ships with macOS 15+; install it on Linux and on older macOS |
| `git` | `check-worktree.sh` resolves the edited path to a repo | **`check-worktree` never fires**; `check-issue-create` still gates a `--repo`-qualified command |
| `gh` | Every workflow skill, for all PR/issue/review operations | The skills cannot run |
| `python3` | `reviewer-setup`'s `bootstrap.py` (stdlib only) | Cannot create a role's App |
| `openssl` | `mint-token.sh` signs the App JWT locally | Cannot mint a role token |
| `curl` | `mint-token.sh` exchanges that JWT with GitHub | Cannot mint a role token |

The `queue` skill alone also needs `hc`, Herdr's command line, and a session
running in a Herdr terminal. Without them it says so and stops.

The two hooks **fail open**, so a missing `jq` or `git` does not block your work
— it silently stops protecting it. Claude Code classes a hook exiting non-zero
and non-2 as a non-blocking error: the edit proceeds, you get a `hook error`
notice naming the missing binary, and *Claude does not see that notice at all*,
so the agent goes on believing the gates are live. `inject-rules.sh` therefore
checks at session start and says so once, in output both you and Claude can see.

`mint-token.sh` checks for its own three and exits with a clear message, so
those fail loudly at the point of use rather than needing a session-start
warning.

## Platform

**macOS and Linux.** Both are exercised. The hooks are `#!/usr/bin/env
bash` scripts invoking only `awk`, `cat`, `cut`, `dirname`, `find`, `git`,
`grep`, `head`, `jq`, `mkdir`, `mktemp`, `printf`, `sed`, `sha256sum` or
`shasum`, `touch` and `tr` — all local text or path processing.
`claim-issue.sh` and `as-role.sh` also read the calling shell's command line
with `ps`, to check that the hooks ran for it. They are
expected to work under Git Bash on Windows, but that has never been tested and
is not claimed.
