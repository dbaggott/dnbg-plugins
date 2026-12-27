# Changelog

What changed for someone using these plugins, newest first. Entries are
assembled at release time from the fragments in `changelog.d/`; see
`changelog.d/README.md` for how to write one.

Releases before this file existed are recorded in the git history; they were not
tagged, and their versions used a two-component scheme that predates the current
`YYYY.M.N`.

<!-- releases below -->

## dnbg-workflow 2026.12.66 — 2026-12-27

New option `issues_as_operator`, empty by default: a list of repos, such as
`acme/app`, where an agent may file an issue under your own login instead of the
author bot's. It is for a project whose automation acts only on issues its owner
opens, which until now ignored every issue an agent filed there.

An agent does so only for work you want that automation to do, and only once you
approve the exact text. Other issues there, and all pull requests, reviews and
comments, still come from the bots. Ask `/dnbg-workflow:setup` to set it.

## dnbg-workflow 2026.12.65 — 2026-12-27

A turn that leaves you nothing to do no longer ends by telling you that the
session can be closed. Its **Done:** line says that nothing is running, what the
agent did or answered, and asks whether there is more to discuss or do, so you
can reply or close the session.

If you use crook, update it too: an older one makes no card from the new line.

## dnbg-workflow 2026.12.64 — 2026-12-25

A queue now opens in a Herdr space of its own, named after its first issue, with
its log in the first tab and each session in a tab beside it. Before, sessions
could run without showing up in Herdr at all.

One queue can hold issues from several repos. Each session starts in a checkout of
its own issue's repo, which the agent finds beside the current one or asks you for.

When a queue ends, its tab stays open as your shell. It shows that everything is
done, or the error and the command that goes on from there. The session that
started the queue is still told.

## dnbg-workflow 2026.12.63 — 2026-12-24

In Claude Code with permissions bypassed, a subagent no longer waits indefinitely
on a permission prompt for a shell command. Claude Code still prompts there, for
example when a command looks like a dangerous removal or is too complex to parse,
and a background subagent's prompt has no time limit. Such a call is now denied
without asking you, and the subagent is told how to carry on.

That includes a prompt that one of your own `ask` rules raises for a subagent, so
you can no longer approve those in this mode. Your main session's prompts are
unchanged.

## dnbg-workflow 2026.12.62 — 2026-12-23

A question an agent raises with `crook ask` no longer reaches you twice. It has a
card of its own, so agents leave it off the line that ends their turn and send
no notification for it.

Reviewers no longer hold back approval because an answer to a finding lacks its
`Design:` line, or gives no cause in it. They judge the fix itself, and still
raise it when the design is the real cause.

## dnbg-workflow 2026.12.61 — 2026-12-23

New `queue` skill: give an agent an ordered list of issues, as in `queue <issue
URL> <issue URL>`, and each is resolved in turn by a normal agent session of its
own. The next session starts once the issue before it closes, and no model runs
while the queue waits.

You answer each session's questions and make its merge yourself. Nothing
supervises the sessions, so issues that need coordinating still belong in
`orchestrate`. When the queue waits on an issue that none of its sessions is
working on, it tells the session you launched it from. It needs Herdr.

## dnbg-workflow 2026.12.60 — 2026-12-21

**If you use crook, run `crook setup --hooks` after this update, on every machine
that runs agents, then restart the agents running there**: a running one can keep
showing its last card. dnbg-workflow no longer writes the labels
[crook](https://github.com/dbaggott/crook) shows as cards: crook now has hooks of
its own that do, and `crook setup` installs them. Until you run it, agents give no
cards. On Codex, trust the new hooks when it asks.

Agents still end turns on the same closing line, and crook reads it as before. If
you don't use crook, nothing changes, except that fewer hooks run and none of them
calls Herdr's `hc`.

## dnbg-workflow 2026.12.59 — 2026-12-20

The hooks that show your agents' asks in crook now write version 4 of the
`crook` label, which carries when each label was written, so a crook card's
info button shows it.
Update crook (https://github.com/dbaggott/crook) to its release that reads
version 4 together with this one. From that release on, crook says which side
to update when the two disagree, rather than showing a validation error.

## dnbg-workflow 2026.12.58 — 2026-12-20

The hooks that show your agents' asks in crook, the operator inbox, now write
version 3 of the `crook` label. A turn that ends on `**Done:** nothing is
running; this session can be closed` asks crook to offer Close terminal, and a
Claude Code turn stopped by the account's usage limit shows as a usage-limit
card instead of an error.
Update crook (https://github.com/dbaggott/crook) to its release that reads
version 3 together with this one: an older crook shows no cards from these
hooks, and a newer crook shows none from an older dnbg-workflow.

## dnbg-workflow 2026.12.57 — 2026-12-19

The hooks that show your agents' asks in crook, the operator inbox, now write
one `crook` label on the agent's Herdr terminal, holding the turn's asks and any
question prompt, in place of the `inbox.ask` and `inbox.prompt` labels. They are now
`write-crook-label.sh` and `write-crook-prompt.sh`.
Update crook (https://github.com/dbaggott/crook) to its release that reads the
`crook` label together with this one: an older crook shows no cards from these
hooks, and a newer crook shows none from an older dnbg-workflow.

## dnbg-workflow 2026.12.56 — 2026-12-19

The merge command an agent hands you is pinned to the commit that was reviewed
(`--match-head-commit`). If anything is pushed to the PR after the reviewer
approved it, GitHub refuses the merge.

Under Herdr, the merge ask the inbox shows now carries that commit, and
[crook](https://github.com/dbaggott/crook) uses it to make the merge itself.
The inbox's Merge button keeps working after every dnbg-workflow update without
running setup again. Setup no longer records a merge performer for the inbox and
no longer lists "Inbox merges", and `merge-pr.sh` is gone.

Rebuild crook from its current `main` before this update arrives. An older crook
reads the new merge ask as malformed and shows no card for that turn.

## dnbg-workflow 2026.12.55 — 2026-12-16

In a Herdr terminal, a Claude Code prompt that asks several questions now tells
the inbox all of them before it appears. `dnbg-inbox` then shows them on one
card, and one Send answers the whole prompt. A prompt with a question that takes
several answers, or with previews beside its options, still shows one question
at a time.

`dnbg-inbox` now shows one card for each agent, with everything its last turn
asked. Update its command, its Herdr mod and its Android app together: an app or
a mod and a machine on different versions say which one to update instead of
showing cards.

## dnbg-workflow 2026.12.54 — 2026-12-14

The inbox writer now labels only the Herdr terminal whose agent ran the hook. It no longer reads `HC_TERMINAL_ID`, which a process shared between sessions passes on from whichever terminal started it.

On Codex, start sessions with `codex --no-daemon` to get inbox cards. A default Codex session runs its hooks in Codex's shared background daemon, so it now writes nothing. Before this change it could put its turn on another agent's terminal.

## dnbg-workflow 2026.12.53 — 2026-12-14

In `dnbg-inbox`, a merge card about a GitHub PR now offers Merge whichever agent
asked, and shows the merge command dnbg composes from GitHub when the inbox
lists it, or why there is nothing to merge yet, in place of the command the
agent wrote at the end of its turn. dnbg-workflow's setup now records where its
merge scripts are, so the inbox finds them on every harness: run the setup once
on Codex, OpenCode or Antigravity CLI to give their inbox Merge. Update
`dnbg-inbox` to a build from this release.

## dnbg-workflow 2026.12.52 — 2026-12-14

Under Herdr, the inbox writer now records the agent's process id in each label
it writes, so a new agent started in the same terminal no longer inherits the
previous agent's cards or dismissals. Update `dnbg-inbox` to a build from this
release: an older one cannot read the new label, and a newer one shows a
"stopped" card for an agent whose label an older dnbg-workflow wrote, until the
updated writer next writes it.

## dnbg-workflow 2026.12.51 — 2026-12-14

In a Herdr terminal, an Antigravity CLI session now writes the dnbg-inbox
contract at each turn's start and end, so its turns get the cards their
`**Your move:**` line asks for. A turn that ends without a reply, such as a
`/compact`, still gets the "stopped without declaring" card.

In a Herdr terminal, a Codex session now writes the dnbg-inbox contract as a
Claude Code one does, so its turns get the cards their `**Your move:**` line
asks for. Codex asks you to trust the new hooks before they run: run the
setup skill again, or trust them in Codex's `/hooks`.

## dnbg-workflow 2026.12.50 — 2026-12-14

In a Herdr terminal, the dnbg-inbox writer now follows the inbox contract
(`dnbg-inbox/protocol/contract.md`). A new or `/clear`ed Claude Code session
no longer shows the previous session's asks as cards. `**Your move:** nothing`
or `none` no longer becomes a card. Each turn now gets its own number from its
start, so a dismissal no longer carries over to a turn that never ended.

## dnbg-workflow 2026.12.49 — 2026-12-14

Under Herdr, the inbox now shows the card a turn asks for even when the session
ends its turn with a background task or agent still running, as every merge
handoff does with its merge watch. Before, no card appeared for such a turn,
not even the generic one. The inbox's turn-end label now also records when the
next turn starts, so update `dnbg-inbox` to a build from this release: an older
one shows "the inbox.ask label could not be read" on every card.

## dnbg-workflow 2026.12.48 — 2026-12-14

A dnbg agent's merge card in dnbg-inbox gets a Merge button. Pressing it merges
the PR the agent's merge command names, choosing the merge the same way as the
command dnbg hands you, and only when that merge would work right now. When the
PR is not ready, such as checks still running where auto-merge is off, nothing
merges and the card says why.

The button merges with the first method the repository allows (squash, then
merge, then rebase). A repository with a merge convention should enforce it in
GitHub's allowed merge methods.

## dnbg-workflow 2026.12.47 — 2026-12-13

Under [Herdr](https://herdr.dev), a Claude Code main session now labels its
terminal at the end of every turn with what the turn's closing line asks of you:
one ask for each action under **Your move:**, as a merge, a question or a check,
with its PR and its command, or none for **Done:**. `dnbg-inbox` reads that
label and shows one card per ask. Outside Herdr, in dispatched agents, and on
Codex, opencode and agy, nothing is labelled.

## dnbg-practices 2026.12.3 — 2026-12-13

- Installs on OpenAI's Codex CLI, from `.codex-plugin/plugin.json` and the repo's Codex marketplace.

## dnbg-workflow 2026.12.46 — 2026-12-13

- Runs on OpenAI's Codex CLI, 0.177.3 or newer, started with `--sandbox danger-full-access`: inside Codex's sandbox a command cannot write `.git`, reach GitHub or keep dnbg's state. Install the four plugins with the line in the README's harness table, then run the setup skill. It grants Codex's trust to dnbg's hooks, which Codex revokes on every dnbg update, and can make `danger-full-access` Codex's default. On Codex, the hooks block with exit 2, an `apply_patch` edit is checked file by file, and the rules and Codex's capability block reach dispatched agents too. A watch is an agent that `wait_agent` waits on. The hook liveness check identifies a call by Codex's tool-call id, and stops with "run the setup again" when Codex no longer trusts a dnbg hook.

## dnbg-work-summary 2026.12.3 — 2026-12-13

- Installs on OpenAI's Codex CLI, from `.codex-plugin/plugin.json` and the repo's Codex marketplace.

## dnbg-agent-summaries 2026.12.3 — 2026-12-13

- Installs on OpenAI's Codex CLI, from `.codex-plugin/plugin.json` and the repo's Codex marketplace.

## dnbg-workflow 2026.12.45 — 2026-12-13

dnbg now runs on opencode 2.5.1 or newer. `opencode plugin add
'github:dbaggott/dnbg-plugins#main'` installs `dnbg-workflow`, `dnbg-practices`,
`dnbg-work-summary` and `dnbg-agent-summaries` as one package. On opencode you
get the always-on rules, the worktree and issue-filing gates, the orchestrate
agents, background watches and the context-size handoff. The README's harness
table and `docs/requirements.md` list it.

Claude Code users see no change.

## dnbg-practices 2026.12.2 — 2026-12-13

- Installs on Google Antigravity's CLI, `agy`, from a root `plugin.json`.

## dnbg-workflow 2026.12.44 — 2026-12-13

- Runs on Google Antigravity's CLI, `agy` 1.5.30 or newer. Install the four plugins with the line in the README's harness table. On agy, the hooks block through agy's JSON deny. The rules and agy's capability block reach every conversation, dispatched agents' included. The orchestrated author and reviewer are defined at dispatch from the same agent files, and the hook liveness check identifies a call by agy's tool-call id. A copy outside agy's user or workspace plugin directory blocks shell commands and file edits with a reason that says how to fix it, rather than letting them through unchecked.
- A harness started inside a Claude Code session, such as `agy` run from Claude's terminal, is now detected as itself rather than as Claude.

## dnbg-work-summary 2026.12.2 — 2026-12-13

- Installs on Google Antigravity's CLI, `agy`, from a root `plugin.json`.

## dnbg-agent-summaries 2026.12.2 — 2026-12-13

- Installs on Google Antigravity's CLI, `agy`, from a root `plugin.json`.

## dnbg-workflow 2026.12.43 — 2026-12-13

Claude Code users see the same notices and hand-off lines as before. Underneath,
the `/clear` hand-off, `/dnbg-workflow:setup`, the `claude update` notice and
the sandbox hint that dnbg's hooks and scripts print, and the minimum client
version check, now come from each harness's own entries, so that other
harnesses can supply their own.

The `setup` skill's version check is now called `client` rather than
`claude-code`, and the skill relays the update instruction the check prints.

## dnbg-workflow 2026.12.42 — 2026-12-13

Claude Code behaves as before. Underneath, everything specific to Claude now
sits behind one interface (the hooks, the tool names, the session id, the
transcript readers), so that other harnesses can be added later.

What you may notice:

- Claiming an issue or writing as a role now checks that dnbg's hooks ran for
  that command. If they did not, because the plugin is disabled or the session
  predates it, the script refuses and says what to do: enable the plugin, or
  start a fresh session.
- Issues are filed through a script that `issue-workflow` names. A bare
  `gh issue create` against a covered repo is blocked even when that skill is
  loaded, and the hook no longer reads your session transcript.
- Hook state, such as the picker-notification marker, now lives under
  `~/.local/state/dnbg-plugins/` rather than Claude Code's plugin data
  directory.

## dnbg-workflow 2026.12.41 — 2026-12-13

Settings now live in `~/.config/dnbg-plugins/config.json`, with a section for
each dnbg plugin, instead of Claude Code's plugin settings, and `/plugin
configure` no longer sets them: `/dnbg-workflow:setup` offers every installed
dnbg plugin's settings, or edit the file. A `DNBG_<PLUGIN>_<KEY>` environment
variable, such as `DNBG_WORKFLOW_OWNERS`, overrides one. The first session
after updating copies each plugin's settings into its section and says so.

dnbg's directories are renamed `dnbg-plugins`. The bots' settings move from
`~/.config/dnbg` to `~/.config/dnbg-plugins`, and retrospectives and findings
from `~/.claude/dnbg` to `~/.local/share/dnbg-plugins`. Both moves happen at
the first session start and leave a link at the old path.

## dnbg-work-summary 2026.12.1 — 2026-12-13

`owners` now comes from this plugin's section of
`~/.config/dnbg-plugins/config.json`, or `DNBG_WORK_SUMMARY_OWNERS`, and no
longer from `/plugin configure`. With `dnbg-workflow` installed, the first
session after updating copies the value you had, and `/dnbg-workflow:setup`
changes it. Without it nothing is copied: set it in the file, or a recap asks
each time.

## dnbg-agent-summaries 2026.12.1 — 2026-12-13

`summary_dir` and `data_dir` now come from this plugin's section of
`~/.config/dnbg-plugins/config.json`, or `DNBG_AGENT_SUMMARIES_<KEY>`, and no
longer from `/plugin configure`. Summary files now default to
`~/.local/share/dnbg-plugins/agent-summaries/`. With `dnbg-workflow` installed,
the first session after updating copies the settings you had and moves existing
files from `~/.claude/dnbg`, and `/dnbg-workflow:setup` changes the settings.
Without it nothing is copied or moved: set your settings in the file, and move
`~/.claude/dnbg/agent-summaries` yourself or set `summary_dir` to it.

## dnbg-comforts 2026.12.1 — 2026-12-13

`standard_model` and `data_dir` now come from this plugin's section of
`~/.config/dnbg-plugins/config.json`, or `DNBG_COMFORTS_<KEY>`, and no longer
from `/plugin configure`. Transcript copies now default to
`~/.local/share/dnbg-plugins/transcripts/`. With `dnbg-workflow` installed, the
first session after updating copies the settings you had and moves your
existing copies from `~/.claude/dnbg`. Without it nothing is copied or moved:
set your settings in the file, and move `~/.claude/dnbg/transcripts` yourself
or set `data_dir` to `~/.claude/dnbg`.

## dnbg-workflow 2026.12.40 — 2026-12-12

For every finding, the first question is now whether it points towards a way
the design can be improved. That covers a finding from the self-review, a PR or
spec review, CI, a bug issue or your report, whether it is fixed or declined.
The question is stated where each finding is answered, not only behind a
pointer, and each answer carries one `Design:` line that names the improvement
or the local cause. Reviewers ask it before posting, post a finding that points
at the design about the design, say when a finding repeats an earlier one's
area, and block an answer with no `Design:` line. A clause, list entry, cap or
carve-out added to cover a case now counts as an exception, as a condition did.

## dnbg-workflow 2026.12.39 — 2026-12-11

After a plain issue's spec review converges, the next-step prompt now offers
only `resolve <URL>` instead of also suggesting `orchestrate <URL>`. You can
still `orchestrate` a plain issue.


## dnbg-workflow 2026.12.38 — 2026-12-09

An agent fixing a bug now asks whether the bug points at a design problem before
patching it. Before the fix, it names the structural alternative, the class of
bug and its siblings, and whether the fix adds an exception, and it checks the
history for earlier bugs in the same area or a bug caused by an earlier fix.
Either signal makes a local patch presumed wrong. The answer goes in the commit
body or the reply to the finding, so a patch fix is visible.

This applies to bugs in behaviour that predates the branch (bug issues, your
reports, CI failing on untouched code) and to review findings, not to every test
that goes red while a branch is being written. A PR reviewer flags an in-scope
fix that carries no written answer.


## dnbg-workflow 2026.12.37 — 2026-12-08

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


## dnbg-workflow 2026.12.36 — 2026-12-07

After a merge, the cleanup script now also lists the open issues the merge may
have left out of date: those the PR links or mentions, and those its issues were
blocking. The agent checks each one and fixes what is wrong, without having to
work out which issues to look at.


## dnbg-workflow 2026.12.35 — 2026-12-07

`take <PR URL> to merge` now loads a short `shepherd` skill of its own instead of
all of `git-workflow`, and one script does its setup: it takes over the issue's
claim, finds the PR's worktree and prints the first review watch. A fresh session
or subagent taking a ready PR to merge starts for fewer tokens. The prompt is
unchanged.

A session that takes over a PR after a push now sees everything posted since the
PR first went to review, rather than only what came after the last commit.


## dnbg-workflow 2026.12.34 — 2026-12-07

The reviewer now posts its reviews through a script, `post-review.sh`, instead
of filling in a shell recipe. The script checks that the PR has not moved, pins
the review to the commit that was read, posts it as the bot, and after a GitHub
server error looks for the review rather than posting it twice. What a review
says, and how it looks on the PR, is unchanged.


## dnbg-workflow 2026.12.33 — 2026-12-07

The merge command in `git-workflow`'s handoff is now chosen by a script instead
of by the agent applying several pages of rules, so the same PR state always
gives the same command. The handoff looks the same. Agents also load less: the
rules are gone from the merge instructions, and a session no longer reads the
repo's merge settings up front.


## dnbg-workflow 2026.12.32 — 2026-12-07

Marking a PR ready is now one script, `mark-ready.sh`, which also prints the
review watch's first call, so an author that starts its watch in a later turn no
longer has to remember when the PR went ready.

With retrospectives on, agents write theirs in one call, from questions a script
they already run has printed, instead of four or five. The questions and the
usage figures are the same.


## dnbg-workflow 2026.12.31 — 2026-12-07

An issue's non-goals now have a definition: work left for later, not constraints
or permanent rejections. `issue-workflow` writes them that way, and the design
review of a tracking issue blocks on one that, with no reason given, limits how
the work is done or rules something out for good.


## dnbg-workflow 2026.12.30 — 2026-12-07

`orchestrate` now hands a ready PR from its author to a fresh shepherd at 150K
tokens of author context, up from 100K. Measured handoffs of smaller contexts
mostly cost more than they saved. A `dispatched_handoff_size` you set yourself
still applies, and the size for your own sessions stays at 200K.


## dnbg-workflow 2026.12.29 — 2026-12-06

`git-workflow` now has authors run a repo's own checks instead of leaving them
all to CI. Linters, type checks and the tests for what changed run after the
self-review and before every later push, which waits for them. The slower test
suite runs once per PR, in the background during the self-review, and nothing
waits for it.

Image builds, end-to-end runs and anything needing credentials stay with CI. A
repo's own instructions on what to run take precedence.


## dnbg-workflow 2026.12.28 — 2026-12-06

Issues now open with an Overview written for you: about a screen of plain
language saying what is wrong, the idea, what changes and the main tradeoff. On a
plain issue or a project's child issue, the full spec for the resolving agent is
folded beneath it. Tracking issues get an Overview and stay unfolded.

When you ask for an issue, you see its Overview in chat and can correct the
design before anything is filed. Say to file without asking to skip the question.

A spec review now sends an issue back when its Overview is missing, doesn't
explain the design, or contradicts the spec. Existing issues gain an Overview
when they are next reviewed as a spec or rewritten. A tracking issue you have
already accepted is not sent back for lacking one.


## dnbg-workflow 2026.12.27 — 2026-12-06

When you send a PR to review from your own session, the session can now start
the reviewer for you. The "Send to review" question offers it: the reviewer runs
in the background, the session answers its rounds, and its reports reach you with
the merge handoff. You can still start the reviewer yourself in a second session.

New option `auto_start_pr_reviewer`, off by default, set with
`/plugin configure dnbg-workflow`: sending a PR to review always starts its
reviewer, without asking who does.

A session whose context is large enough to hand the PR off now gives you one
step instead of two: `/clear`, then one prompt. The fresh session starts the
reviewer.

Review rounds with a reviewer started this way begin sooner, since each side
tells the other when a round is ready instead of waiting for its watch to settle.


## dnbg-workflow 2026.12.26 — 2026-12-06

`orchestrate` now gets three of its mechanical steps from tested scripts instead
of working them out from prose on every run: the prompts it dispatches agents
with, whether a ready PR goes to a fresh agent, and whether a merge handoff is
passed on to you.

With a merge handoff, the decisions the orchestrator made on its own are picked
out by how each logged row's **Basis** opens. A row it cannot place is listed and
marked `unclassified` rather than left out.


## dnbg-workflow 2026.12.25 — 2026-12-06

Fixed the picker hook blocking questions that a push notification did precede.
It read the session transcript, which Claude Code writes late, so it often missed
a notification made moments before. It now tracks the notification in a small
marker file per session, kept in the plugin's data directory, and no longer reads
the transcript.

A question sent in the same message as its notification can still be blocked
once if Claude Code starts both at the same instant; asking again goes through.


## dnbg-workflow 2026.12.24 — 2026-12-06

A new hook makes the push notification before a picker dependable. When a main
session asks you a multiple-choice question without having sent a notification
since your last message or its last question, the question is held back once
and the session is told to notify first. A notification the app chose not to
deliver, because the terminal was active, still counts. Subagents are not
affected, and a harness without push notifications is held back at most once
per question.


## dnbg-workflow 2026.12.23 — 2026-12-06

An issue filed by an agent that `orchestrate` dispatched now gets the spec-review
offer you get for an issue filed in your own session ("Spec-review it now?", or
straight to the review with `auto_run_spec_reviews` on). Before, its review was
skipped and the `review <URL> as a spec` prompt sat unseen in the agent's report.
The orchestrator answers the review's rounds alongside the run and collects its
result at the end.


## dnbg-workflow 2026.12.22 — 2026-12-06

The context size at which a ready PR is handed to a fresh shepherd is now two
settings. In your own session it rises from 100K to 200K tokens, so a mid-sized
PR no longer asks you for a `/clear` and a pasted prompt at ready; an author the
orchestrator dispatched still hands off at 100K, where it costs you nothing.
Change either with `/plugin configure dnbg-workflow` (`main_session_handoff_size`,
`dispatched_handoff_size`), and `/dnbg-workflow:setup` shows the values in force.

## Migration
The 200K default assumes a 1M-token context window. On a 200K window the session
compacts before it gets there, so set `main_session_handoff_size` to `100000`.


## dnbg-workflow 2026.12.21 — 2026-12-06

A shepherd can now take a set of sibling multi-repo PRs to merge together. It
claims the shared issue once, runs one watch per PR in one draft directory, and
gives a single merge handoff listing the siblings in the merge order the
implementer gave. The handoff at ready, the dispatched author's report and
`orchestrate`'s shepherd prompt now name every sibling in that order.


## dnbg-workflow 2026.12.20 — 2026-12-06

Agents now look for a findings entry already written on the PR before writing one, and name its path instead. A shepherd no longer duplicates the author's entries, and an author no longer writes its own entry for a Not this PR item the reviewer already recorded. A finding the author declined and the reviewer still holds keeps an entry from each, as before.


## dnbg-workflow 2026.12.19 — 2026-12-06

`orchestrate` now tells the shepherd that takes over a ready PR to handle
reviewer feedback on its own, as the author was already told. A shepherd now
works through every review round with findings without stopping to ask,
including findings attached to an approval.


## dnbg-workflow 2026.12.18 — 2026-12-06

`orchestrate` no longer stops to ask you about a degenerate case the issue never
considered: when following the issue literally would leave an option, prompt or
output that does nothing or duplicates another one, in a state the issue does
not name, the orchestrator lets the author drop it and records the decision on
the issue. The merge handoff lists it with the other departures
settled without you. Anything that removes a choice that still does something
still comes to you.


## dnbg-workflow 2026.12.17 — 2026-12-06

The notification that the next step is yours now comes at the end of the turn, after the session has written its report, instead of before it. Arriving on the notification no longer means waiting while the report is still being written.


## dnbg-workflow 2026.12.16 — 2026-12-06

A session now sends its notification when the next step is yours even when you seem to be at the terminal: the rule says it wins over the notification tool's own advice to hold back. The tool still drops a notification on its own when you're at the terminal, so this adds no noise there.


## dnbg-workflow 2026.12.15 — 2026-12-05

Sessions now send a push notification whenever they hand you an action, not
only when they happen to read the findings report's rules. A new always-on
rule, "Notify when the operator owes an action", has the session that talks to
you end every turn on **Your move:** while anything it handed you is still
outstanding (listing every such item, even on a turn spent on other events),
notify once for each new item, and notify just before each question picker. A
question asked in plain text, such as after you decline a picker, now counts
as an action owed. A reviewer's approval still owes you nothing and still ends
on **Done:**.


## dnbg-workflow 2026.12.14 — 2026-12-05

An author whose context is 100K tokens or more when its PR goes ready now hands the PR to a fresh **shepherd** context, which takes it from ready to merge. Every request after ready otherwise re-reads the whole implementation context.

In a main session, the author closes out, hands its claim over, and ends with two steps for you: start the reviewer as before, then run `/clear` and paste `take <PR URL> to merge`. Under `orchestrate`, the author pauses at ready, the orchestrator measures it with the new `context-size.sh --agent=<id>`, and it either dispatches a shepherd or tells the author to carry on. Below 100K nothing changes.


## dnbg-workflow 2026.12.13 — 2026-12-05

An attended `orchestrate` run now hands over to a fresh session when its context
reaches 250K tokens instead of 150K, or, when the size can't be read, from its
48th wake instead of its 20th. You start a successor far less often.

A headless run, with no one to start its successor, is unchanged: it still
restarts after 40 wakes or at the first compaction.


## dnbg-workflow 2026.12.12 — 2026-12-05

When you decline a question picker, by rejecting it or by answering that you'd rather talk it through, the agent now settles that question in conversation and doesn't re-open a picker for it, even where a skill says to ask with one. Later questions use a picker as usual.


## dnbg-workflow 2026.12.11 — 2026-12-05

A reviewer running in its own session no longer sends a notification when it approves, since the approval leaves you nothing to do in that session. Where an agent authored the PR, its merge handoff still notifies you. On a PR no agent authored, approval sends no notification; GitHub's own review notification is the signal.


## dnbg-practices 2026.12.1 — 2026-12-04

`coding-practices` adds E10: a past decision is evidence, not authority. Before following an earlier decision, check whether its reasoning still fits the situation, and change course, saying why, when it doesn't. A running project's decisions still bind its own work.


## dnbg-workflow 2026.12.10 — 2026-12-04

A tracking issue now closes out on a closeout issue, not a closeout PR. Decomposition files it as the last child, labelled `closeout` and blocked by every other child. The orchestrator files it itself for a project that has none. The orchestrator works it in the main session: it runs the end-to-end criteria no child recorded and settles the findings with you, posting each result as a comment there. The reviewer grades the whole project on that issue. When the reviewer accepts, the orchestrator closes the closeout issue and the tracking issue. You have no closeout PR to merge.

The closeout no longer writes an as-built design document into the repo. The closed tracking issue keeps the design and its IDs. Decisions in a tracking issue no longer carry a `Revisit if:` clause, and the design review no longer asks for one. `project-status` now points a parent whose work is done at `orchestrate`.

## Migration
A project already partway through a closeout PR has to finish on the new flow. Close that PR unmerged and run `orchestrate <tracking issue URL>`, which files the closeout issue.


## dnbg-workflow 2026.12.9 — 2026-12-04

New option `auto_run_spec_reviews`, off by default, set with
`/plugin configure dnbg-workflow`. When it is on, an issue an agent files in your
own session goes straight to a spec reviewer without asking "Spec-review <issue>
now?", unless you said beforehand not to review it. "Who runs the spec review?"
is also answered with a spawned reviewer. While it is off, those questions point
you at the option. `/dnbg-workflow:setup` shows whether it is on.


## dnbg-workflow 2026.12.8 — 2026-12-04

An orchestrator now settles two kinds of author departure itself instead of
escalating them to you: one the issue's own requirements or acceptance criteria
force, and a protective check on an input the issue's own change introduces,
which turns a silent wrong outcome into a correct one or an explicit error. Each
is logged as a decision row on the issue, and the merge handoff lists them so you
see them before merging. Anything wider, such as a new flag or a check on an
interface that already existed, still comes to you.


## dnbg-workflow 2026.12.7 — 2026-12-04

**New: a PR watch that was lost is re-armed from GitHub.** When a watch ends
without a line to re-arm from (killed mid-wait, a conflict dealt with, or a PR
taken over from another session), the author and the reviewer now run
`watch-arm.sh`, which prints the watch to start. For an author it also prints
one read of everything posted since the PR went to review, so nothing that
landed while no watch ran is missed. At the merge stage it checks that the head
is approved first.

**Behavior that changes under you:** after pushing a fix, an author no longer
edits the new head into the re-arm line. A running watch follows the author's
own pushes, and every printed line is run as printed.

**A wake reads in one call.** What a watch prints for you to act on now starts
at a `── report ──` line, and a small review round is printed there in full
rather than only named by its file. A build that goes red without naming a
failing test shows the failing job's log up to its error.


## dnbg-workflow 2026.12.6 — 2026-12-03

**Behavior that changes under you:** the reviewer now decides what each note on
a PR leads to, rather than leaving notes on an approval for the author to weigh.
A note the reviewer expects fixed in this PR makes it request changes. On an
approval, every remaining note is labelled either **Not this PR**, which is
recorded as a follow-up, or **Author's call**, which depends on something only
the author can check.

An approval labelled this way no longer asks you whether to fix its notes or
merge as-is: its Not this PR items are listed as follow-ups in the merge
handoff, and an Author's call item the author finds real is fixed, with one
more review. An approval without the labels, such as one from a human
reviewer, still asks.

Once changes are requested, the reviewer also includes smaller fixes it would
otherwise skip, since a round is already due. Code comments and PR
descriptions are flagged only when they would mislead someone into a real
mistake.


## dnbg-workflow 2026.12.5 — 2026-12-03

A scheduled `orchestrate` restart now hands its issues to the next session,
which picks them up without asking whether its predecessor is gone. It still
asks after a predecessor that died.

`project-status` now offers a tracking issue's closeout PR for merging only
once it is out of draft and approved at its latest commit. Until then it says
to keep orchestrating. It also counts an open PR in a multi-repo change's other
repo as work in progress.

Inside an orchestrated run, an author that builds a departure from the issue
without asking first is sent back to post the question. Each new decision gets
an ID no earlier decision on the issue has used. A change the operator
volunteers in conversation is recorded on the issue, so a restart no longer
loses it.


## dnbg-workflow 2026.12.4 — 2026-12-03

An author no longer counts a CI rerun that was cancelled or never started as the
test's second failure. `gh run watch --exit-status` exits non-zero for those
just as for a failed run; `git-workflow` now has the author read the run's
conclusion first, and rerun once more if the PR's head has not moved. A
timed-out rerun still counts as a second failure.

Five reference passages that apply only on a rarely taken path now sit behind
the condition that sends an agent to them, so a run that doesn't take the path
no longer reads them. Merging a PR in a GitHub stack, and rebasing a stacked
PR whose base moved, are now in `git-workflow`'s `references/stacked-branch.md`.
The reviewer's issue wait is in its own `references/issue-wait.md`, and
`orchestrate`'s branch-loaded session in `references/branch-loaded-session.md`.
`findings-review`'s report now tells dispatched agents up front to skip "The
closing line". The procedures themselves are unchanged.


## dnbg-workflow 2026.12.3 — 2026-12-03

Fixed `git-workflow` telling the author that the first review round already
included the PR's whole diff. It includes only changes since the review watch
started, usually none, so an author resumed without the code in context could
believe it had read a diff it never saw. It now says to fetch the diff with
`gh pr diff` when needed.


## dnbg-workflow 2026.12.2 — 2026-12-03

Picking up an issue, or starting or restarting `orchestrate` on one, now reads a
one-line-per-item digest of the issue's thread rather than every comment: the
claim, each decision-log row with its answer, open delegated questions, the
latest review verdicts, and new operator comments, each linking to its comment.
On a long thread this is a few kilobytes where the full thread was close to a
hundred. Collecting a tracking issue's decision rows now filters each thread
down to those rows before reading it.


## dnbg-workflow 2026.12.1 — 2026-12-03

`reviewer`, `orchestrate`, `git-workflow` and `issue-workflow` load less text up
front. Branches most runs never take, such as a resolver refusal, a probe, a
restart or a refused push, now live in reference files that the skill reads when
the run reaches them, so a session carries less context on every request. What
each skill does is unchanged.


## dnbg-workflow 2026.11.29 — 2026-11-29

`orchestrate` no longer asks about an issue's operator steps before dispatching
its author. It prints each step with when the work needs it, then has the author
stop at each step when the work reaches it and asks you then: **Done** lets the
author continue, **Not yet** keeps it stopped until you say the step is done.
Only a step needed before the author's first action is still asked before
dispatch.


## dnbg-workflow 2026.11.28 — 2026-11-23

With retrospectives off (the default), a close-out no longer writes a
retrospective file or posts a `Usage:` comment. A new hook blocks the
retrospective script whenever the `retrospectives` option is not `true`, and the
session-start note now says outright that retrospectives are off.

An off-mode close-out also costs less: the agent answers only the two questions
it reports as `Friction:` lines, instead of reading and answering the whole
retrospective prompt.


## dnbg-workflow 2026.11.27 — 2026-11-17

`reviewer-setup` now creates bots from one page, laid out like the page that connects a machine to an existing bot: a row per bot, each with numbered steps to create it on GitHub, install it, and confirm. The page ticks each step as it lands, including the install, which it reads from GitHub. The setup run ends once every bot it created is installed, so the agent no longer has to ask whether you have finished installing.


## dnbg-comforts 2026.11.4 — 2026-11-17

The band's prompt-cache estimate now reads as a countdown to cold, such as
`cache cold in ~31m` (`<1m` in the last minute), instead of `cache ~warm 31m`.


## dnbg-workflow 2026.11.26 — 2026-11-15

A role's close-out after its work ends is now a few script calls instead of a
string of hand-run steps. `post-merge.sh` does the author's whole post-merge
cleanup in one call: it reads the PR's state, removes the branch's worktree
wherever it is, fast-forwards the default branch, and deletes the local and
remote branches as the repo's settings require. If one step fails, the rest
still run, and the result line names the step that failed.

With retrospectives on, `write-retrospective.sh` writes the retrospective file.
Its `--begin` form prints the prompt to answer, and the call after it reads the
run's usage, writes the file with its frontmatter, and posts the `Usage:`
comment. The file's layout and the comment's format are unchanged, so
`process-review` reads the new files as it read the old ones.


## dnbg-comforts 2026.11.3 — 2026-11-14

Fixed the usage band losing track of things after a `/clear`. Its prompt-cache
estimate stuck at `cache none`, and now counts down again from the first turn
after the clear. A cache lifetime reported by a model switch, the pending-update
hint and the compaction point now carry through a `/clear`, and switching model
after a `/clear` no longer announces a long-saved model as newly saved for all
future sessions.


## dnbg-practices 2026.11.3 — 2026-11-13

The plugin now states its minimum Claude Code version, v2.1.207, in its manifest. Claude Code enforces that field from v2.1.323, which is already above the floor, so nothing is blocked today; it will be when a later release raises the floor past v2.1.323.


## dnbg-workflow 2026.11.25 — 2026-11-13

A session on a Claude Code older than the plugins support now opens with a notice
naming the version you need and the one running, and telling you to run
`claude update`. That is v2.1.207, or v2.1.299 with `dnbg-comforts` installed
for you or the current project.
Before, the notice only pointed at `/dnbg-workflow:setup`. The check reads the
version of the client actually running, not whichever `claude` is first on your
PATH. The `setup_notice` option still turns it off.

The plugin also states its minimum Claude Code version in its manifest. Claude
Code enforces that from v2.1.323, above the current floor, so it blocks nothing
until a later release raises the floor past it.


## dnbg-work-summary 2026.11.3 — 2026-11-13

The plugin now states its minimum Claude Code version, v2.1.207, in its manifest. Claude Code enforces that field from v2.1.323, which is already above the floor, so nothing is blocked today; it will be when a later release raises the floor past v2.1.323.


## dnbg-agent-summaries 2026.11.4 — 2026-11-13

The plugin now states its minimum Claude Code version, v2.1.207, in its manifest. Claude Code enforces that field from v2.1.323, which is already above the floor, so nothing is blocked today; it will be when a later release raises the floor past v2.1.323.


## dnbg-comforts 2026.11.2 — 2026-11-13

The plugin now states its minimum Claude Code version, v2.1.299, in its manifest. Claude Code enforces that field from v2.1.323, which is already above the floor, so nothing is blocked today. On an older client, `dnbg-workflow` now tells you at session start to update.


## dnbg-all 2026.11.3 — 2026-11-13

The plugin now states its minimum Claude Code version, v2.1.299, in its manifest, since it installs `dnbg-comforts`. Claude Code enforces that field from v2.1.323, which is already above the floor, so nothing is blocked today; it will be when a later release raises the floor past v2.1.323.


## dnbg-comforts 2026.11.1 — 2026-11-13

New plugin: small conveniences for the session itself, on any forge. Install it
alone with `claude plugin install dnbg-comforts@dnbg`, or through `dnbg-all`.
Needs Claude Code v2.1.311 or newer.

- `/later <note>` leaves Claude a note it reads on its next turn, without
  starting a turn now.
- A dim band above the prompt shows context fill and where auto-compact runs,
  your plan's usage windows with their resets, and an estimate of how long the
  prompt cache stays warm, highlighted once it is cold. Off a subscription it
  shows the session's cost instead. It refreshes on its own and spends no
  tokens doing it.
- When the session runs on a model other than your standard one, the band names
  it: red when it costs more, blue when it costs less. You are also notified
  when the model saved for future sessions changes to another. Set your
  standard with `/plugin configure dnbg-comforts` (default `opus`).
- The band says when a plugin update is downloaded and waits for a restart.
- Before each compaction the transcript is copied to
  `~/.claude/dnbg/transcripts/<session id>/`. The copies are kept until you
  delete them.


## dnbg-all 2026.11.2 — 2026-11-13

`dnbg-all` now also installs `dnbg-comforts`, the new plugin of session
conveniences: `/later` notes, a usage band above the prompt, a notice when your
saved model changes, and a transcript copy before each compaction. It needs
Claude Code v2.1.311 or newer; the other plugins keep their own floor.


## dnbg-workflow 2026.11.24 — 2026-11-13

Setting up on a second machine now connects it to the bots you already have
instead of offering to create them again. `/dnbg-workflow:setup` and
`reviewer-setup` look for each role's bot on GitHub first; for one that exists
you generate a private key in its settings on GitHub, and the downloaded
key is checked against the bot, saved, and removed from your Downloads folder.
Nothing is reinstalled, and each machine has a key of its own, so one machine
can be revoked by deleting its key.

Creating a bot for a role that already has one is now refused unless you give
the new one a name, so a duplicate can no longer be made by accident.

A default bot name is now kept within GitHub's 34-character limit, by
shortening a long login. Before, a login over 15 characters failed on GitHub's
form when the orchestrator bot was created.


## dnbg-workflow 2026.11.23 — 2026-11-12

Retrospectives and findings entries now live under one directory,
`~/.claude/dnbg/`, as `retrospectives/` and `findings/`, instead of
`~/.claude/dnbg-retrospectives/` and `~/.claude/dnbg-findings/`. A new
`data_dir` setting moves both at once; `retrospective_dir` and `findings_dir`
still override either one.

The old directories are no longer read. Move any entries in them to the new
ones to keep them in `findings-review` and `process-review`. A
`retrospective_dir` or `findings_dir` you set yourself is unaffected.


## dnbg-agent-summaries 2026.11.3 — 2026-11-12

Summary files now default to `~/.claude/dnbg/agent-summaries/` instead of
`~/.claude/dnbg-agent-summaries/`, under a new `data_dir` setting shared in name
and default with `dnbg-workflow`. A `summary_dir` you set yourself is unaffected.

The old directory is no longer read. Move any files in it to the new one to keep
them in `summary-review`.


## dnbg-workflow 2026.11.22 — 2026-11-12

`/dnbg-workflow:setup` now checks whether auto-update is on for the marketplace
the plugin came from. Before, it told you to turn it on every time, even after
you had. It shows ✅ when the `/plugin` toggle has it on, or
`extraKnownMarketplaces.<marketplace>.autoUpdate` in `~/.claude/settings.json`
does, and ➖ with the steps to turn it on otherwise. `DISABLE_AUTOUPDATER`
without `FORCE_AUTOUPDATE_PLUGINS=1` counts as off.


## dnbg-workflow 2026.11.21 — 2026-11-12

The section `velocity-tradeoff` tells a repo to add to its `CLAUDE.md` to opt in
is now two sentences: load the skill when sizing a change, and only the operator
ends the opt-in. A repo that opted in with the longer section needs no change.


## dnbg-workflow 2026.11.20 — 2026-11-12

`/dnbg-workflow:setup` now ends on one list of your whole setup: each setting,
what it is now, and how to change it. Anything still needed is marked ❌ at the
top with its next step, and the optional settings sit in the same list instead
of under a separate heading. The summary directory shown is the one you set, not
the default, and a link to the configuration docs closes the list.

The session-start notice now shows while anything setup needs is missing,
which adds a missing tool, a `gh` with no login, an unsupported Claude Code and
a role configuration error to the two it covered before. It is turned off with
the new **setup_notice** option (`/plugin configure dnbg-workflow`) rather than
by a marker file. If you had silenced it by answering none or declining the
reviewer bot, it comes back once: turn it off with the option.
`~/.config/dnbg/setup-acknowledged` is no longer read and can be deleted.

After saving your accounts, setup tells you to run `/reload-plugins`, which is
enough for them to take effect in the running session.


## dnbg-workflow 2026.11.19 — 2026-11-12

New: `/dnbg-workflow:setup` checks what your install still needs and walks you
through only that. It asks which GitHub accounts the workflow applies to and
saves your answer, offers to create the reviewer, author and orchestrator bots,
and flags a missing command-line tool, a `gh` with no login or a Claude Code
older than the supported floor. It ends on a summary of where setup stands and
the optional extras. Run it again at any time to see what is left, or
`/dnbg-workflow:setup owners` to change the accounts.

Behavior that changes under you: while no account is set or the reviewer bot
has no GitHub App, a new session opens with a one-line notice pointing at
`/dnbg-workflow:setup`. Until now neither was announced, so a fresh install
enforced nothing and could run no review without saying why. The notice is
shown to you and costs the agent no context. If you mean to leave the accounts
empty, say so in `/dnbg-workflow:setup` and the notice stops.

Creating the bots is smoother. The browser pages are restyled, a run that
creates several bots ends on one page with an install button for each, and that
page says how to choose which repos a bot is installed on. The agent no longer
narrates where keys are stored.


## dnbg-workflow 2026.11.18 — 2026-11-11

Sending a PR to review now tells you where the review comes from. Outside
`orchestrate`, nothing starts a reviewer for you, and the session used to mark
the PR ready and wait half an hour in silence. It now ends that turn with the
prompt to paste into a new session, `review <PR URL>`, and the message you get
when no review arrives names the same prompt.

When no reviewer bot is set up, filing an issue and handing a design or a decomposed
set to review offer `reviewer-setup` instead of starting a reviewer that fails,
and sending a PR to review names `reviewer-setup` before the prompt.


## dnbg-workflow 2026.11.17 — 2026-11-11

Removed links to a private repository, which nobody reading the installed
plugin could open, from the skills and scripts.

`orchestrate` on a tracking issue no longer keeps a note, per child, of what
each author's last report was waiting for. Nothing in the skill read it.


## dnbg-work-summary 2026.11.2 — 2026-11-11

Fixed `work-summary` reading an `owners` setting that this plugin never had.
There was nowhere to set it, and the skill's searches could fail with a shell
error instead of running.

`dnbg-work-summary` now has its own `owners` setting: the GitHub orgs and logins
whose repos a recap searches. Set it from `/plugin`. It is separate from
`dnbg-workflow`'s setting of the same name, so with both plugins installed, set
each. Left empty, the skill asks which org or login to search each time.


## dnbg-practices 2026.11.2 — 2026-11-06

`coding-practices` gains naming rule N4: say allowlist and blocklist or
denylist rather than whitelist and blacklist, following the pair the
surrounding system already uses. The old words stay only where they match a
name you don't own, such as an external API's field or a tool's flag.


## dnbg-practices 2026.11.1 — 2026-11-02

The plugins have moved to `dbaggott/dnbg-plugins`, under a new license: PolyForm
Internal Use 1.0.0 or PolyForm Strict 1.0.0, at your option. A company may use
the plugins internally, with changes, including while building products it
sells. Anyone may use them personally, unchanged. Neither license allows
distributing or selling them. See `LICENSE`.

## Migration
Installs made from the old `dbaggott/claude-plugins` stop receiving updates.
Run `/plugin marketplace remove dnbg`, then
`/plugin marketplace add dbaggott/dnbg-plugins`, then install your plugins
again, since removing a marketplace can uninstall them. If your settings name
the marketplace source in `extraKnownMarketplaces`, change its `repo` there too.


## dnbg-workflow 2026.11.16 — 2026-11-02

The plugins have moved to `dbaggott/dnbg-plugins`, under a new license: PolyForm
Internal Use 1.0.0 or PolyForm Strict 1.0.0, at your option. A company may use
the plugins internally, with changes, including while building products it
sells. Anyone may use them personally, unchanged. Neither license allows
distributing or selling them. See `LICENSE`.

## Migration
Installs made from the old `dbaggott/claude-plugins` stop receiving updates.
Run `/plugin marketplace remove dnbg`, then
`/plugin marketplace add dbaggott/dnbg-plugins`, then install your plugins
again, since removing a marketplace can uninstall them. If your settings name
the marketplace source in `extraKnownMarketplaces`, change its `repo` there too.


## dnbg-work-summary 2026.11.1 — 2026-11-02

The plugins have moved to `dbaggott/dnbg-plugins`, under a new license: PolyForm
Internal Use 1.0.0 or PolyForm Strict 1.0.0, at your option. A company may use
the plugins internally, with changes, including while building products it
sells. Anyone may use them personally, unchanged. Neither license allows
distributing or selling them. See `LICENSE`.

## Migration
Installs made from the old `dbaggott/claude-plugins` stop receiving updates.
Run `/plugin marketplace remove dnbg`, then
`/plugin marketplace add dbaggott/dnbg-plugins`, then install your plugins
again, since removing a marketplace can uninstall them. If your settings name
the marketplace source in `extraKnownMarketplaces`, change its `repo` there too.


## dnbg-agent-summaries 2026.11.2 — 2026-11-02

The plugins have moved to `dbaggott/dnbg-plugins`, under a new license: PolyForm
Internal Use 1.0.0 or PolyForm Strict 1.0.0, at your option. A company may use
the plugins internally, with changes, including while building products it
sells. Anyone may use them personally, unchanged. Neither license allows
distributing or selling them. See `LICENSE`.

## Migration
Installs made from the old `dbaggott/claude-plugins` stop receiving updates.
Run `/plugin marketplace remove dnbg`, then
`/plugin marketplace add dbaggott/dnbg-plugins`, then install your plugins
again, since removing a marketplace can uninstall them. If your settings name
the marketplace source in `extraKnownMarketplaces`, change its `repo` there too.


## dnbg-all 2026.11.1 — 2026-11-02

The plugins have moved to `dbaggott/dnbg-plugins`, under a new license: PolyForm
Internal Use 1.0.0 or PolyForm Strict 1.0.0, at your option. A company may use
the plugins internally, with changes, including while building products it
sells. Anyone may use them personally, unchanged. Neither license allows
distributing or selling them. See `LICENSE`.

## Migration
Installs made from the old `dbaggott/claude-plugins` stop receiving updates.
Run `/plugin marketplace remove dnbg`, then
`/plugin marketplace add dbaggott/dnbg-plugins`, then install your plugins
again, since removing a marketplace can uninstall them. If your settings name
the marketplace source in `extraKnownMarketplaces`, change its `repo` there too.


## dnbg-workflow 2026.11.15 — 2026-11-02

The usage sweep's per-agent count, which `process-review` quotes in its
**Usage** section, is now named `transcripts` instead of `sessions`, both in
the report's table and in the JSON twin's `agents` entries. It always counted
transcripts, one per main session or agent dispatch, so an orchestrated run
that dispatched three authors showed three "sessions" for the author. The
report's frontmatter count of transcripts read is now `transcripts_read`.
Sweep reports already written keep the old names.


## dnbg-workflow 2026.11.14 — 2026-11-02

`process-review` now reports usage. Each run starts the usage sweep and reads
the `usage` its batch's retrospectives record, and its report gains a
**Usage** section: requests and token counts summed by role, each session
owner's total with the agents it dispatched listed under it, the previous
report's tables beside them, and the sweep report cited by path. A reference
file that two or more retrospectives list under **Read but not used** is
reported as a split candidate. A change in usage is drafted as an issue on
judgement, quoting both reports' tables, until you set a threshold.

With retrospectives on, each role's retrospective now records what its run
cost: the new `session-usage.sh` finds the agent's own transcript and reports
its request count and token counts (input, cache writes, cache reads, output)
in the retrospective's frontmatter. A session's owner also gets one line per
agent it dispatched, and posts the session's figures on the issue as a comment
starting `Usage:`, so a run split across restarts can be added up from the
issue. The orchestrator now writes a retrospective when it restarts, not only
when it stops.

Retrospectives gain a fifth heading, **Read but not used**, for reference files
an agent read and did not need.

A new script, `usage-sweep.sh`, reads your local Claude Code transcripts for a
date range and reports what the plugin's agents cost: per agent type, the
sessions, requests, token counts and wakes; per plugin file, how often the
installed copy was read; and one row per transcript. It writes a Markdown
report and a JSON twin under the retrospective root's `_usage/` directory.
Reads of a checkout's copy of the plugin are counted apart, so developing the
plugin does not inflate the read counts.

`process-review` no longer reads those reports as retrospectives.


## dnbg-workflow 2026.11.13 — 2026-11-01

An author that `orchestrate` dispatches no longer re-reads the claim reference
at pickup. When its prompt says the issue, or the issues, are already claimed
under its session id, it runs only `claim-issue.sh` for each issue and, when
every one reads `OWN`, goes straight to resolving the issue. Any other claim
result still sends it through the full claim check, as before.


## dnbg-workflow 2026.11.12 — 2026-11-01

Filing an issue now states the direction's acceptance criterion in one sentence
before testing whether it is a project, so a direction already cut into pieces
is no longer judged piece by piece and filed as independent issues when its goal
needs more than one of their PRs. The check also says what a tracking issue
buys: a review of all its children's PRs against the goal's criteria, and, under
`orchestrate`, a close-out that runs that criterion.


## dnbg-workflow 2026.11.11 — 2026-11-01

The `author-orchestrated` and `reviewer-orchestrated` subagents no longer get the Artifact tools (`Artifact`, `ArtifactComments`, `ArtifactData`), which neither uses. That covers every place they are dispatched: `orchestrate`, and the spec reviews `issue-workflow`, `findings-review` and `process-review` spawn. In a session with artifacts enabled, it keeps the `Artifact` tool's definition out of every turn's context. A session without those tools launches both agents as before.


## dnbg-workflow 2026.11.10 — 2026-11-01

`git-workflow`, `orchestrate`, `reviewer` and `issue-workflow` load less text. Branches most runs skip, or first need late, now sit in reference files read only when their condition holds: draft files, the operator check before review, multi-repo changes, stacked branches, sandboxed sessions, the defect-pass exemptions and the approval check in `git-workflow`; operator steps, a dead or predecessor agent and an issue still open after its merge in `orchestrate`; the draft-PR picker in `reviewer`. Skills that send an agent to draft files now point at `git-workflow/references/draft-files.md` instead of the whole `git-workflow` skill.


## dnbg-workflow 2026.11.9 — 2026-11-01

Under a tracking issue, the orchestrator now runs its larger bookkeeping reads
in short-lived subagents that reply in a line or two, so those reads no longer
sit in its context through every later wake: collecting decision rows from more
than three children, a merge's sweep of more than one sibling, and the scan for
review findings that recur across children's PRs, which now reads each PR's
inline review comments with their file paths. The orchestrator still makes
every decision, escalation and message to an author.


## dnbg-workflow 2026.11.8 — 2026-11-01

The orchestrator now posts a decision-log row with one `decision-row.sh` call,
which composes the row's comment, posts it under the orchestrator role, and,
under a tracking issue, appends the parent's decision-log table row that links
it. A re-run reuses an identical comment rather than posting a second, so a
call whose outcome is unknown is safe to repeat.


## dnbg-workflow 2026.11.7 — 2026-11-01

`orchestrate` now restarts on the size of its context rather than on a count of
its wakes. An attended orchestrator reads its context size at each wake and
hands over to a fresh session at 150K tokens, at the first compaction, or, when
the size cannot be read, after 20 wakes; before, it waited for 40 wakes, which
almost no run reached. Once a restart is due it starts no new work and waits for
the authors already running to open their PRs. Each wake of a long run re-sends
less, since the context it re-sends stays smaller.

A headless orchestrator, with no one there to start its successor, keeps the old
triggers: 40 wakes or the first compaction.


## dnbg-workflow 2026.11.6 — 2026-11-01

A reviewer's PR watch no longer wakes it for a red build alone. The failing
checks now arrive as the `checks=` field on its next push, comment or review,
and a window with nothing else in it ends quietly. The author's watch still
wakes on a red build.

In issue mode, a reviewer no longer re-runs PR discovery after a PR watch
comes back idle. It still runs after every other return, and always when the
PR closes.


## dnbg-workflow 2026.11.5 — 2026-11-01

On a tracking issue, the orchestrator now marks a decision-log row `applied`
with `log-row.sh --set-state`, which changes only that row's State cell and
confirms the write against a concurrent writer, instead of reading the whole
parent body into its context and writing it back by hand.


## dnbg-workflow 2026.11.4 — 2026-11-01

Rules that `git-workflow`, `issue-workflow`, `orchestrate` and `reviewer` each
restated now have one full statement, with shorter copies elsewhere: the role
resolver's mechanics live in `git-workflow`'s "Acting as the author", full-URL
references in the always-on rule, and the version stamp's rationale in
`reviewer`. The GitHub-only and "Related skills" sections are shorter. An agent
with these skills loaded together carries less repeated text.


## dnbg-workflow 2026.11.3 — 2026-11-01

In an attended Claude Code session (terminal, desktop app, VS Code), a watch now
serves its whole six-hour window in one run instead of ending every 105 minutes
with an `IDLE window_left=` result to re-arm from. Those sessions put no time
limit on background commands, so the split only cost a wake. Unattended sessions
(`-p`, the Agent SDK, CI, cloud) keep the 105-minute ceiling, as does any session
that does not set `CLAUDE_CODE_SESSION_ATTENDED=1`, and an explicit
`WINDOW_CEILING` still wins in both.


## dnbg-workflow 2026.11.2 — 2026-11-01

A review watch that wakes on a new review, comment or push now fetches the
review round itself and names the file it wrote it to, so the agent reads the
round on the turn it wakes instead of spending a turn fetching it. If that
fetch fails, the watch prints the command to run, as before.


## dnbg-workflow 2026.11.1 — 2026-11-01

Every result line from `watch-pr.sh` and `watch-issue.sh` now carries an `act=`
field naming what the result calls for in the role and stage the watch was
armed for, such as `round`, `rearm` or `report`, or `read` where the caller's
reference has to decide.

Agents now read the watch references (`watch.md`, `watch-results.md`,
`issue-mode-wait.md`, `spec-review-wait.md`) and `merge.md` once per session
rather than on every return, wait or re-verdict, and read them again only after
an `ERROR`, a watch that returned no result line, or a context compaction. The
orchestrator reads `triage.md` once, before the first question, and again only
after a compaction.


## dnbg-agent-summaries 2026.11.1 — 2026-11-01

Fixed two agents writing the same summary file losing each other's changes. An
agent now creates a summary with Write and changes one only with Edit, never
through the shell, and applies a refused change again to the file as it now
stands. A summary the sweep archives while an agent is still updating it is
moved back out of `archive/` and marked active, rather than written again beside
the archived copy.

The sweep now skips, and reports, a file it was about to archive that another
writer changed after the sweep read it, instead of archiving it.


## dnbg-workflow 2026.10.111 — 2026-10-31

Fixed the merge sweep's read of the issues a closed issue blocks. The sweep named
`gh issue view --json blocking` without its shape, so the first `jq` read of it
failed. A new `issue-blocking.sh` lists the open blocked issues and ends on a
result line, and the sweep now treats any `ERROR` from it as an incomplete sweep
rather than an empty one.


## dnbg-workflow 2026.10.110 — 2026-10-31

A reviewer running in its own session no longer tells you to merge when it approves. Its handoff turn ends on `Done:`, naming the PR watch still running, and its notification carries the verdict and short SHA, such as `PR 570 approved at 1a2b3c4`. The merge command still comes from the author's handoff, which reads the merge state; on a PR no agent authored, there is none.


## dnbg-workflow 2026.10.109 — 2026-10-31

A reviewer on a tracking issue no longer wakes on its first tick for child PRs it already knows about. While it watches the closeout PR, its watch on the parent now excludes every PR a fresh `pr-sources.sh` run on the parent finds, the closeout PR included, rather than the closeout PR alone.


## dnbg-workflow 2026.10.108 — 2026-10-31

In `orchestrate`'s stacked mode on GitHub, each stacked PR now joins its base PR's GitHub stack. When you merge a PR in a stack, GitHub rebases the PRs above it itself, so no author rebases and force-pushes after your merge, and a stacked PR's merge handoff carries a command that lands it together with every approved PR below it. That command is GitHub's asynchronous merge (`gh api --method PUT …/merge-async`), since GitHub refuses `gh pr merge` on a PR in a stack; it returns before the merge happens, and the author's watch reports the landing. Where the stack could not be formed, the handoff and the rebase work as before.


## dnbg-workflow 2026.10.107 — 2026-10-31

`orchestrate` gains a stacked mode for a tracking issue whose operator cannot merge for a while. Ask for it at dispatch ("orchestrate `<URL>`, stacked"), or accept it when offered at the first merge handoff that blocks a waiting child. A child whose one blocker has an approved PR is then dispatched on that PR's branch, and approved PRs waiting on a merge no longer fill the cap on children in flight. When you merge the stack bottom-up, each next PR's author rebases it past the merged base and asks for a fresh approval instead of stopping on the conflict.

An operator leaving for a while can also delegate a class of question to the orchestrator at dispatch, and the decision log records each answer given under that delegation as such.


## dnbg-workflow 2026.10.106 — 2026-10-30

A new always-on rule keeps project status out of Claude Code's auto-memory.
What shipped, what is open, which PR resolves what and where an issue stands
are read from GitHub when needed, never saved as a memory, and a memory no
longer restates a decision its issue or PR already records. New memories hold
only what nothing on GitHub or in the code does: a way of working you asked
for, a fact outside any repo, or a pointer to where a decision is recorded.

The rule governs what gets written from now on. Status memories saved before
the update stay in your memory store until you remove them.


## dnbg-workflow 2026.10.105 — 2026-10-30

Spec reviews now say that `gh issue view --json` cannot read an issue's
`lastEditedAt`, on both the reviewer's and the issue author's side, and the
author's side names the query that does, printing `null` for a body that was
never edited. Agents had been spending a failed call on `gh issue view` before
finding the query.


## dnbg-workflow 2026.10.104 — 2026-10-30

Filing an issue from an agent summary file now sets the summary's status the way
`dnbg-agent-summaries` defines it, with a `Filed as` line naming the issue,
rather than marking it `superseded` by the issue's URL.


## dnbg-agent-summaries 2026.10.2 — 2026-10-30

A summary filed as one or more issues now carries a `Filed as <URL>` line under
its title naming every issue, and is marked `retired`, or left `active` when it
stays the deeper context, instead of `superseded` by a single issue URL.
`superseded` now means only that a newer summary file replaces it. A sweep that
finds a summary still marked `superseded` by an issue URL proposes the new form
and writes the `Filed as` line for you.

The sweep no longer proposes a status for a file without one from a banner word
such as "SHIPPED" or "Filed as", which matched one finding's status deep in a
file and a banner the file's next sentence contradicted. It reads what the file
says about itself, quotes the line its proposal rests on, and proposes `active`
as borderline when the file's own words conflict, so a file you still use is not
proposed for archive on a word it happens to contain.


## dnbg-workflow 2026.10.103 — 2026-10-30

Releases of these plugins are now published by a GitHub App dedicated to this
repository, `claude-plugins-dbaggott`, installed on it alone. A credential that
leaks from another repository can no longer publish a release here. The release
workflow's own actions are pinned to commit SHAs, so a moved tag cannot change
what runs in the job that holds the release credential.


## dnbg-workflow 2026.10.102 — 2026-10-30

Filing an issue from an agent summary file now marks that summary `superseded`
by the new issue, when `dnbg-agent-summaries` is installed.


## dnbg-agent-summaries 2026.10.1 — 2026-10-30

New plugin. Agents' summary files (outstanding work, research, design proposals,
issue drafts) now have a home and a lifecycle: one directory, set with
`summary_dir` (default `~/.claude/dnbg-agent-summaries`), and a `status:` in each
file's frontmatter saying whether it is still needed (`active`, `superseded` or
`retired`). The `summary-review` skill sweeps the directory: it archives what is
superseded or retired into `archive/`, flags files older than 60 days for you to
keep or archive, and moves nothing until you approve.

## Migration
If your own `CLAUDE.md` tells agents where to write summaries, set `summary_dir`
to that directory and remove the section; the skill replaces it. Until you do,
agents have two conventions to follow.


## dnbg-all 2026.10.1 — 2026-10-30

`dnbg-all` now also installs `dnbg-agent-summaries`, which keeps agents' summary
files in one directory with a status field and sweeps the stale ones into an
archive.


## dnbg-workflow 2026.10.101 — 2026-10-28

The PR and issue watches read the clock once per poll instead of once per
question, cutting about a dozen `date` process starts from every tick of a
long-running watch. Nothing a watch reports changes.


## dnbg-workflow 2026.10.100 — 2026-10-28

A turn that leaves the next step to you now ends on it. The last line reads **Your move:**, repeating the merge command, URL or prompt it needs, or **Done:**, saying whether anything is still running and whether the session can be closed. A merge handoff repeats its merge command at the bottom, so it's the last thing on screen.

When the next step is yours, the session also sends a notification through Claude Code's `PushNotification`, which reaches you when you're in another window. A finished `orchestrate` run notifies too. Dispatched subagents do neither, because the orchestrator adds the line and the notification when it passes their reports on.


## dnbg-workflow 2026.10.99 — 2026-10-28

Picking up a tracking issue that has no children and no acceptance row now asks
the acceptance question when its latest design-mode review is still `READY`
against the body as it stands, instead of starting another review. This covers
an earlier "Not yet" answer and a session that ended before asking. A stale or
non-design-mode `READY` still leads to a review.

`project-status` agrees: `issue-stage.sh` now says `next=accept` only for a
current design-mode `READY`, and adds a `round=current|stale|not-design`
evidence key beside it, with `round_url` naming the round when it is current.
`ready-set.sh`'s parent object gains `verdict_mode`, `verdict_current` and
`verdict_url`, and `issue-reviewer` now states the form its round comments
use for the `lastEditedAt` they were reviewed against.


## dnbg-workflow 2026.10.98 — 2026-10-28

Fixed a role's config directory being read differently by `reviewer-setup` and
by every later role call. Setup no longer takes `--config-dir`, which stored an
App where nothing else looked for it: set `DNBG_<ROLE>_CONFIG_DIR` instead, for
setup and every later call alike. A value of that variable in the `~alice/...`
form is now refused by both, and named at session start, rather than read as two
different directories.

`XDG_CONFIG_HOME`, which both already honoured, is now documented: when set, a
role's directory defaults to `$XDG_CONFIG_HOME/dnbg/<role>/`.

## Migration
A setup script passing `--config-dir <path>` to the `reviewer-setup` bootstrap
must export `DNBG_<ROLE>_CONFIG_DIR=<path>` instead; the flag is now an error.


## dnbg-workflow 2026.10.97 — 2026-10-28

Retrospectives written when answering a spec review of an issue now carry the
`spec-author` role, so `process-review` reports that friction apart from a PR
author's. Files written before this change still read, counted under `author`.


## dnbg-workflow 2026.10.96 — 2026-10-28

Several skill cross-references that pointed at the wrong file or section now land where they say, and the dispatch-time decision-log row reads `none, asked at dispatch` in both of `orchestrate`'s files. The configuration note shown when `retrospective_dir` is overridden now names only `process-review` as the skill that spells out the default.


## dnbg-workflow 2026.10.95 — 2026-10-28

The spec-review offer for a batch of filed issues is written once, in
`issue-workflow`'s `references/filing.md`, "Offer the spec review for a batch".
`findings-review`, `process-review` and `orchestrate`'s close-out point at it
instead of each carrying its own copy, so all three now hand over the prompts
the same way when the review is declined or no operator can be asked.


## dnbg-workflow 2026.10.94 — 2026-10-28

The close-out sites across `git-workflow`, `reviewer`, `issue-reviewer`,
`issue-workflow` and `orchestrate` now route through `process-review`'s
"When a retrospective is written" instead of naming a retrospective file, its
path or a Retrospective section. With retrospectives off (the default), an agent
following its close-out line no longer writes a file the setting forbids, and a
dispatcher no longer asks a subagent for a path that does not exist.


## dnbg-workflow 2026.10.93 — 2026-10-28

Fixed a set review that could never converge after a decomposition. Decomposing
a tracking issue could leave a late decision unapplied above the record of the
filed children, which the design review then flagged as a finding. Decomposing
now applies every pending decision, the design's acceptance included, before it
records the filing.


## dnbg-workflow 2026.10.92 — 2026-10-28

Decomposing a tracking issue now claims it first, so two sessions given the
same tracking issue can no longer both file a set of child issues and overwrite
each other's edits to it. The second one stops and says who holds the claim.

The claim is released when the set review of the children ends, so the
`orchestrate` session that comes next does not read it as someone else's.


## dnbg-workflow 2026.10.91 — 2026-10-28

`fetch-issue-set.sh` takes `--json-out=<file>`: the set goes to the file, which
`jq` reads directly, and stdout carries only the result line. The file's
directory is created, and on an error the file is left empty, so it never holds
an earlier run's set. The reviewer, issue-reviewer and orchestrator recipes use
it, so they no longer split the object from the result line by hand.


## dnbg-workflow 2026.10.90 — 2026-10-28

Fixed re-reviews after a merge from base or a rebase showing the base's changes as the PR's. `pr-round.sh` now reports `diff=interdiff` when the PR's merge base moved, and its diff section holds only the files whose own change differs from the one last reviewed, rather than every base commit in between. It falls back to the old delta wherever GitHub's compare cannot give a complete answer, such as a binary file or a PR touching 300 files or more.


## dnbg-workflow 2026.10.89 — 2026-10-28

Fixed two ways a role App's credentials could be read back. The short-lived
token used to sign in as an App no longer appears in the process list while it
is being exchanged, where any user on the machine could read it, and a failing
private key command is no longer echoed into the session's output, where a
vault token passed as one of its arguments would have been logged.

Setting up pushes as the author now refuses, by name, a plugin path containing
`"`, `$`, a backtick, a backslash or a newline, which the push would otherwise
have run through the shell.


## dnbg-workflow 2026.10.88 — 2026-10-28

Fixed the reviewer sending you to `reviewer-setup` when its bot is refused as
`shared-identity` (two roles configured with one App) or `no-login` (the App's
login is unknown), which a plain setup run skips. The reviewer skill now gives
each its own remedy: setup for one role alone (`--roles <role>`), or the App's
`slug` set beside the role's other settings. It also says that the `--login`
call reports a refusal on stdout with exit 0, and to stop and report any reason
it does not list.


## dnbg-workflow 2026.10.87 — 2026-10-28

Corrected `issue-reviewer`'s description of who writes issues. It said issues
are filed and edited under your own GitHub account; they go up as the author
bot when one is set up, as `issue-workflow` already did. A documentation fix
only: nothing posts differently.


## dnbg-workflow 2026.10.86 — 2026-10-28

Fixed `orchestrate` stopping while its reviewer was still running. It stopped
on the reviewer's close-out for a PR, but an issue-mode reviewer keeps watching
the issue after each PR closes, and writes its retrospective only once no PR is
open and the issue is closed. So the orchestrator collected retrospectives
before the reviewer's existed, and a PR that joined the issue later was
reviewed with nobody listening.

The reviewer now ends its issue-mode assignment with its own report, opening
`**Reviewer close-out: assignment ended**`, and the orchestrator stops on that.
When the issue is still open after its last PR merged, the orchestrator asks
whether to close it; leaving it open tells the reviewer to end its assignment
anyway, and a session without `AskUserQuestion` leaves it open unless its
prompt says otherwise.


## dnbg-workflow 2026.10.85 — 2026-10-28

`orchestrate` now covers several issues with no parent in one session. Issues
each resolved by their own PR run side by side, held back while an earlier one
touching the same file is in flight. A set resolved by one PR gets one author
and one reviewer naming every issue, with decisions logged on the issue each
affects.

Retrospectives for such a set are named for its first issue, by repo and number, and list
every issue's URL in `issue:`, which `process-review` reads.


## dnbg-workflow 2026.10.84 — 2026-10-28

Fixed parallel agents in one session publishing each other's drafts. An agent
that went looking for its earlier PR description in the shared scratchpad could
find a sibling's draft and post it as its own.

Every agent the plugin dispatches now gets its own draft directory, named in its
prompt, and drafts its PR descriptions, issue bodies, comments and reviews there
under fixed names. A session nobody dispatched creates one at its first draft.
Before posting, an agent now recreates the directory if the scratchpad vanished
and refuses to post an empty body.


## dnbg-workflow 2026.10.83 — 2026-10-28

A reviewer grading a criterion met by a recorded run now compares the run commit with the tree the PR will actually land (`git merge-tree` of the head onto the base branch), and recomputes that at every grading. Before, it diffed only the run commit against the PR's head, so a run voided by an unrelated merge to the default branch went unnoticed, including at a project's closeout. An author's per-file record of changes that leave the run standing now covers default-branch changes too, using the same comparison.


## dnbg-workflow 2026.10.82 — 2026-10-28

A reviewer on an issue now takes its first issue wait's `since` from the assignment step itself: the posted "acting as reviewer" comment's own time, or, when it skipped the post because the comment already exists or the post failed, a snapshot taken after that. Before, `since` came from a snapshot that had to run after the post, and a reviewer posting under the operator's login, because no reviewer App was set up, could wake on its own comment when it ran its first reads in a different order.


## dnbg-workflow 2026.10.81 — 2026-10-28

An acceptance criterion met by a recorded run, such as an eval, no longer has
to be run before the PR leaves draft when review fixes would likely void it.
When the run's paths overlap the skill text the PR changes, the author can mark
it pending in the PR description and make it after the first review round with
no blocking finding, so a single run usually suffices.

`reviewer` grades that pending run, and a re-run already in progress, as a
conditional approval rather than a blocking finding, and re-verdicts on the
run's record when it lands. When its own findings will void a run, it asks for
the run after the fixes instead of grading the current one. Neither the author
nor `orchestrate` hands the PR off for merge until the re-verdict on a pending
run is in, and `orchestrate` asks the operator for their part of a deferred run
only once the conditional approval is in.


## dnbg-workflow 2026.10.80 — 2026-10-28

An orchestrated reviewer whose turn carries several reports, such as a handoff for one PR and a close-out for a sibling that merged on the same wake, now gives each its own first line, and the orchestrator scans the whole turn for those lines instead of reading only its first. Before, every report after the first went unseen: a missed handoff meant its findings were not relayed before the merge, and a missed close-out left the orchestrator waiting.


## dnbg-workflow 2026.10.79 — 2026-10-28

`pr-sources.sh` now prints each PR's state (`state=OPEN`, `MERGED`, `CLOSED`, or
`unknown` when the PR could not be read) on its result line. The skills that find
an issue's PRs filter on it instead of running `gh pr view` on every hit, so an
issue with a long history of merged or unrelated PRs costs one call instead of
one per PR.


## dnbg-workflow 2026.10.78 — 2026-10-28

In a Claude Code sandboxed session, setting up pushes on a worktree you take
over or continue now works sandboxed, once that setup has run in the repository
before. A failed setup's error now names the file it could not write, gives
git's own reason, and says a sandbox is the likely cause.

`git-workflow` step 4 now lists what a sandboxed session must run outside the
sandbox: creating a worktree, the first setup in a repository, and the first
push, since each writes the main checkout's `.git/config`, which the sandbox
never allows. Pushes and `gh` calls also need `github.com` and
`api.github.com` allowed for network access.


## dnbg-workflow 2026.10.77 — 2026-10-28

A `reviewer` re-review after a rebase that only moved the PR's base, such as
dropping a squash-merged parent's commits, now recognises that the reviewed
content is unchanged instead of showing the new base's changes as if they were
the PR's. What is left before re-approving is a read of the PR's own diff against
its new base for any change it would revert, rather than a hand comparison in a
scratch clone.


## dnbg-workflow 2026.10.76 — 2026-10-28

`process-review` now asks the spec-review question once for the issues it files in your own repos, and on "Spec-review it now" starts one set reviewer per repo, instead of asking once per filed issue and starting a reviewer for each. Gaps reported upstream still get no offer.


## dnbg-workflow 2026.10.75 — 2026-10-28

The `retrospective_dir` setting's description in the plugin configuration no
longer says only `orchestrate`'s agents write retrospectives there. It now says
retrospectives are written there whenever the `retrospectives` option is on.


## dnbg-workflow 2026.10.74 — 2026-10-28

An author or reviewer now writes each findings entry at its handoff, before the merge, and names its path on the item there, rather than leaving it for the post-merge close-out. A finding declined because the operator said to gets no entry from either side: the author's decline reply names where the operator said so, and both reports list it under Observations.

Process friction that did not stop the task is no longer offered for filing at send-to-review or in a handoff; it waits for the close-out.


## dnbg-workflow 2026.10.73 — 2026-10-28

The PR reviewer now reports twice: a handoff when it approves, so its findings
reach you before you merge, and a close-out when the PR merges or closes, a
delta against that handoff. Each opens with a fixed first line, and an
orchestrated run relays the reviewer's handoff beneath the author's and waits
for the reviewer's close-out before it stops.

The reviewer now writes a findings entry for every finding it raised that is
still unaddressed at its approval, alongside the author's entry for one it
declined; `findings-review` and a tracking issue's closeout merge that pair as
one item.


## dnbg-workflow 2026.10.72 — 2026-10-28

A new `retrospectives` setting, off by default, decides where the process
friction an agent meets goes when its part of the work ends. Off, no
retrospective file is written: the agent's report lists, one line each, where a
skill was wrong or had to be worked around, and offers to file those upstream
with your approval of the text. On, every close-out writes a retrospective file
for `process-review` to read later, and says nothing more about that friction.

If you relied on retrospectives being written, turn the setting on from
`/plugin`.


## dnbg-workflow 2026.10.71 — 2026-10-28

Every role now closes out its part the same way, whether an `orchestrate` run
dispatched it or you started it yourself: the author once its PR merges or
closes, the PR reviewer when its review ends, both sides of a spec review where
it ends, and the orchestrator at Stop. Each gives its report and writes a
retrospective, so a standalone author or reviewer now leaves one too.

The Summary / Observations / Actionable report is defined once, in
`findings-review`'s new `references/report.md`, and each role's skill cites it
with a line per heading for what its role reports.


## dnbg-workflow 2026.10.70 — 2026-10-28

Filing a plain issue now ends with an offer to spec-review it: "Spec-review it
now" spawns the reviewer and the filing session answers its rounds; "Not now"
gives the `review <URL> as a spec` prompt to paste later. `findings-review` and
an `orchestrate` closeout ask once for the whole batch of issues they file and
review them as a set.

`issue-workflow`'s filing steps moved from `references/creating.md` to
`references/filing.md`, and the spec-review wait mechanics to
`references/spec-review-wait.md`.


## dnbg-workflow 2026.10.69 — 2026-10-28

The retrospective format now lives with `process-review`, the skill that reads
it, at `process-review/references/retrospective.md`; the orchestrator's own
retrospective and the findings fold into a tracking issue moved to
`orchestrate/references/findings-fold.md`. A spec reviewer's retrospective now
carries the role `issue-reviewer`, apart from a PR reviewer's `reviewer`, and
`process-review` still counts older files that used `reviewer` for both.


## dnbg-workflow 2026.10.68 — 2026-10-28

`process-review` now saves each report under the retrospective root, in
`_reviews/`, and by default the next run reads only the retrospectives written
since the last full or delta run, plus the files behind its singletons. A
problem seen once in one run and again in a later one is now found as a
pattern, and a pattern already reported with no new evidence is not drafted
again. Name `all` to force a full read.


## dnbg-workflow 2026.10.67 — 2026-10-28

The reviewer now re-verdicts when an author answers its last blocking finding without a new commit, such as a fix made only in the PR description or a rebuttal the reviewer accepts. Before, it resolved the thread and left its CHANGES REQUESTED standing on a head it no longer objected to, and the PR could not merge.


## dnbg-workflow 2026.10.66 — 2026-10-27

The old `followup_dir` setting and the `~/.claude/dnbg-followups/` directory are no longer read. 2026.10.65 kept both as fallbacks after the rename to `findings_dir` and `~/.claude/dnbg-findings/`.

## Migration
If you set `followup_dir`, set `findings_dir` to the same path. Move any open entries under `~/.claude/dnbg-followups/`, or under a custom follow-up directory, into your findings root, keeping the `<owner>/<repo>/` subdirectories. `findings-review` and the closeout no longer see entries left behind.


## dnbg-workflow 2026.10.65 — 2026-10-27

Follow-up entries are now **findings entries**. They live in
`~/.claude/dnbg-findings/` instead of `~/.claude/dnbg-followups/`, and the
`followup-review` skill is now `findings-review`. The `followup_dir` setting is
renamed `findings_dir`. A value you set under the old name is still used while
`findings_dir` is empty, and `findings-review` still sweeps entries left in
`~/.claude/dnbg-followups/`. Both fallbacks will be dropped in a later release.
If you had set `followup_dir`, move its entries into the new directory when you
set `findings_dir`, since nothing sweeps a custom old directory after that. Agents now
also write an entry for an observation about the code, not only for an
Actionable item, and for a reviewer's comment the author left unacted on.

A tracking issue's **Friction log** is now its **Findings log**, which holds
what the project found about its own code, drawn from the findings entries the
children's runs wrote. Process friction stays in the retrospectives. At
closeout you decide each finding: file a follow-up issue, drop it, or defer it
to `findings-review`. The closeout no longer files plugin-tooling issues
upstream, and `process-review` no longer reads a tracking issue, only the
retrospective files.

An open tracking issue written before this release still has a
`## Friction log` heading. Rename it to `## Findings log` by hand before its
next orchestrated run, or its findings have nowhere to go.


## dnbg-workflow 2026.10.64 — 2026-10-27

An issue whose work needs something only the operator can do, such as a
browser flow, installing an App or providing a credential, now names it under
`## Operator steps`, and decomposition asks for that section on each child that
needs it. `orchestrate` asks the operator about those steps before dispatching:
once at the start of a tracking-issue run, listing every child's steps together,
or at dispatch for a single issue. The author is told which are already done,
instead of finding out only when it reaches the step.


## dnbg-workflow 2026.10.63 — 2026-10-27

Decomposing a tracking issue now checks whether two children would rewrite the
same section of a file before leaving them independent. A shared section gets a
dependency, moves into one child, or is split by sentence between the two
bodies, so parallel children are told up front who owns the shared text instead
of finding out in review. A file near a size cap that a test enforces counts as
one section when both children add to it.

A design review of a tracking issue now checks that each child in the candidate
decomposition can meet the requirements it covers when it merges: the code each
one needs ships in that child or in one it depends on. It also checks that a
requirement moving a write to a different role is covered by the child that owns
the place the write happens. Either failure is a blocking finding on the parent,
caught before the children are filed rather than during decomposition.

An author now treats adding to or removing from an interface the issue spelled
out (its calls, flags, variables, exit codes or outputs), or moving where the
issue said a value is computed, as a design change to surface, rather than a
routine choice. A dispatched author asks before building it.


## dnbg-workflow 2026.10.62 — 2026-10-27

When a review finding is fixed only in the PR description, the author now
replies on the finding to say so. Editing the description alone does not wake
the reviewer's watch, so before this the reviewer could sit idle until someone
happened to comment.


## dnbg-workflow 2026.10.61 — 2026-10-27

Fixed spec reviews stopping after their first round. `issue-reviewer` now arms
the wait for the author's response as the last step of posting every round that
did not converge or halt, so a `CHANGES REQUESTED` round is followed up when the
author answers instead of going unread.

Fixed the merge wait sometimes telling you a PR needed a human to unblock it when
it was seconds from mergeable. GitHub can briefly report a PR as blocked just
after its last check finishes; the merge wait now re-reads after a few seconds
before calling a block final, so it keeps waiting and catches the merge.


## dnbg-workflow 2026.10.60 — 2026-10-26

The author is now a role with its own GitHub App. Once you create it with
`reviewer-setup` (`--roles author`, or alongside the others), the author's
PRs, pushes, comments, thread replies, claims and filed issues post as the
author bot, so you can approve its PRs yourself, and your own comments on its
PRs and issues wake it. Commits stay authored by you. Without an author App,
everything posts as you, as before, and the session-start notice says so.

Pushes go through a credential helper that `git-workflow` installs in each
worktree's own git config, minting a fresh token per push; the main checkout is
untouched. A worktree with an SSH `origin` now pushes over HTTPS, through that
helper. With no author App, that means `gh`'s token rather than your SSH key,
which needs the `workflow` scope to push workflow files (`gh auth status`).


## dnbg-workflow 2026.10.59 — 2026-10-26

`orchestrate` now posts under its own GitHub App: its claims, `Decision log:`
rows, questions, tracking-issue body edits and friction-log relays go through
the new `orchestrator` role, so a watch can tell them from your own comments by
login. Create the App with `reviewer-setup` (`--roles orchestrator`); it needs
only `issues` write and the mandatory `metadata` read, with no access to code
or pull requests.

Until you do, the orchestrator posts as you, exactly as before, and the
session-start notice names it. `log-row.sh` gains `--as=<role>`, whose result
line names the login it wrote as.


## dnbg-workflow 2026.10.58 — 2026-10-25

Agent roles now get their GitHub identity through one resolver,
`scripts/as-role.sh`, in place of the reviewer's hand-exported `GH_TOKEN`. Each
role is data under `roles/<role>/` with its own App, config directory
(`~/.config/dnbg/<role>/`) and `DNBG_<ROLE>_*` variables; the reviewer is the
only role so far, and an existing reviewer setup keeps working with no re-setup.
`reviewer-setup` can create Apps for several roles in one run.

The reviewer's and issue-reviewer's writes, including issue mode's "acting as
reviewer" comment, now post through the resolver as the bot, and its watches
take the bot's login from it. `claim-issue.sh` gains `--as=<role>`, which
claims under a role while assigning your own login. A role without an App falls
back to your account only if its data allows it, and a session-start notice
names each one that does; the reviewer never falls back.


## dnbg-workflow 2026.10.57 — 2026-10-24

Handing an issue to spec review, after filing a tracking issue or decomposing
one, now asks who runs the reviewer. The recommended choice has the session spawn
the reviewer itself and answer its rounds as they come back, so you don't paste
anything.
If you'd rather run the reviewer in your own session, where you can talk to it,
you get one prompt to paste, and the filing session says it will answer the
findings and starts watching for the first round straight away. Before this,
nothing told you which session answers, and the filing session didn't watch
until you told it the reviewer had started.


## dnbg-workflow 2026.10.56 — 2026-10-17

Fixed `issue-workflow`'s description being cut off at `#245`, which YAML read as
the start of a comment. Everything after it never loaded, including the trigger
to load the skill before reading any file or opening a worktree on issue pickup.
The full description now loads.


## dnbg-workflow 2026.10.55 — 2026-10-17

Filing an issue now includes a check on whether the work is a project. When
the direction needs more than one PR, carries decisions a second issue would
cite, or has an acceptance criterion no single PR can run, `issue-workflow`
offers to file it as a tracking issue instead of a plain one, and the same
offer comes up when a plain issue grows into one.


## dnbg-workflow 2026.10.54 — 2026-10-17

Added the `project-status` skill: ask "what's next on <issue URL>" and it says
which stage of the project flow the issue or tracking issue is at, the evidence
for that, and the exact prompt to paste in a fresh session (`review <URL> as a
spec`, `answer the spec review on <URL>` to accept a passed design,
`decompose <URL>`, `orchestrate <URL>`, `resolve <URL>`, or merge the closeout
PR). It only reads; it claims and writes nothing.

The lookup is `scripts/issue-stage.sh`, which prints the stage as one result
line built from the existing claim, project, ready-set and PR-source scripts.


## dnbg-workflow 2026.10.53 — 2026-10-17

Each stage of the project flow now ends by naming the next one. When a spec
review converges, a plain issue gets the `resolve` or `orchestrate` prompt to
paste; a tracking issue whose design review is `READY` gets an "Accept the
design?" question that writes the acceptance row and gives the `decompose`
prompt; and a decomposition or set review ends with the `orchestrate` prompt for
the parent. Each recommends running the next stage in a fresh session.

Asking to resolve a tracking issue that has no children yet no longer stops with
nothing offered: an accepted design gets a "Decompose it now" choice, and one not
yet accepted gets the design-review prompt.


## dnbg-workflow 2026.10.52 — 2026-10-17

A criterion met by a recorded run (an eval, a live exercise) can now name the
behavior the run proves beside the paths whose change voids it. A later change
under those paths no longer forces a re-run when the author's record on the PR
shows it leaves that behavior as it was, and the reviewer grades that statement
rather than the path list alone. Criteria naming paths alone keep their old
meaning; the issue reviewer now recommends the behavior sentence for them rather
than blocking on it.


## dnbg-workflow 2026.10.51 — 2026-10-17

Added an operator check before review: an issue can declare, in a
`## Operator check before review` section, that the operator wants to look at the
work before it is polished and reviewed. The author brings the work up from the
recipe in that section once the work is complete, stops with a reachable URL,
takes the operator's feedback round by round, and only on "proceed" runs its
self-review and sends the PR to review. The bot review still runs afterward.

`issue-workflow` asks whether to add the check when an issue's approach touches
anything a person sees or interacts with; an orchestrator records a check the
operator asks for at dispatch time on the issue, so a restart knows whether the
check is still pending, and a headless run posts the recipe and worktree for the
operator to run themselves.


## dnbg-workflow 2026.10.50 — 2026-10-16

`orchestrate` now handles a subagent that ends `failed` on an API or usage-limit
error: the orchestrator resumes it with `SendMessage` once the limit resets, and
dispatches a replacement only when the agent cannot be reached. A replacement
author's prompt names the dead author's worktree and unpushed commits, which the
orchestrator's GitHub reads cannot see, along with the review round it was
answering and any scratch issues or labels it created.


## dnbg-workflow 2026.10.49 — 2026-10-16

`orchestrate` no longer has a session working one child of a tracking issue
write the parent's decision-log table, which the parent's orchestrator alone
edits. That session now writes only the `Decision log:` comment on the child,
and the parent's orchestrator collects those comments into its table on start,
when a child closes, and before the closeout folds the log into the design.


## dnbg-workflow 2026.10.48 — 2026-10-16

Actionable items in agents' reports no longer vanish when the operator doesn't
act on them at merge time. The author's merge handoff, the reviewer's report and
the orchestrator's Stop now keep each Actionable item as a follow-up entry under
`~/.claude/dnbg-followups/<owner>/<repo>/`, and name its path in the report. The
new `followup_dir` option moves that location.

The new `followup-review` skill sweeps those entries later. It checks each one
against the repo's current default branch, merges duplicates, and proposes
filing, dropping or keeping it, with the issue text drafted. Nothing is filed
until you approve the exact text, and your decision is recorded in the entry so
it never comes up again.

`git-workflow`'s merge wait now says how to arm the merge-stage watch when there
is no `── re-arm ──` line to edit, because the review watch died without a result
or the PR was taken over from another author. The head, the verdict SHA and
`since` all come from one `pr-verdict.sh` call, which now also prints
`verdict_at=`, the time the standing verdict was submitted.


## dnbg-workflow 2026.10.47 — 2026-10-16

`git-workflow`'s review-watch reference is now two files: arming and re-arming
the watch, read when a PR goes to review, and what each watch result means, read
when the watch returns. The reference had nearly reached the size an agent can
read in one call, past which the read is cut off mid-file. The results file
says which results the merge-stage instructions handle differently.


## dnbg-workflow 2026.10.46 — 2026-10-16

The PR watch's `result=CHECKS` now names the failing tests, as
`failed_tests='<names>'`, when the failed job's log carries TAP `not ok` lines,
so an author no longer digs them out of the log by hand.

`git-workflow` now says what to do when a check fails in a test the diff doesn't
touch: rerun the failed jobs once and wait on the rerun. A pass is a flake to
report, not a change to the PR; a second failure on the same head is
investigated as a finding.


## dnbg-workflow 2026.10.45 — 2026-10-16

An orchestrator folding a child's retrospective into its tracking issue now edits the parent's Friction log only when it orchestrates the parent. A child orchestrator working the issue alone posts the items as a comment on the parent, opening `Friction log items from <child URL>`, and the closeout folds those comments into the log before disposing of it; `process-review` reads them too. `issue-workflow`'s tracking-issue reference now states that, while the children are being worked, the parent's orchestrator is the body's only writer, and a merge sweep comments on such a parent rather than editing it. The retrospective of a design change's re-review is now folded into the parent's Friction log as well.

The reviewer now posts every review through the reviews endpoint with the body
read from a file (`jq --rawfile`), so a finding containing an apostrophe or a
newline no longer breaks the posting command. The review is pinned to the SHA
that was read (`commit_id`), so a commit pushed while the reviewer was writing no
longer receives a verdict on code nobody read; the head is also re-read just
before posting, and a move sends the reviewer back to cover the new commits. The
`<!-- reviewed-sha -->` stamp is now written from that same SHA. The unpinned
`gh pr review` verdict-only form is gone; a verdict-only review is the same
payload without inline comments.


## dnbg-workflow 2026.10.44 — 2026-10-16

The reviewer's issue mode no longer arms an issue-level wait while every open PR it found is under its own PR watch, as in an orchestrated run, so a merge wakes it once rather than twice. It arms the wait only when no PR is open or one is held as a draft, with `since` taken after its "acting as reviewer" comment so that comment cannot wake it. A replacement reviewer that finds that comment already on the issue does not post another.


## dnbg-workflow 2026.10.43 — 2026-10-16

The reviewer now removes the directories `fetch-tree.sh` extracts PR trees into
when the PR closes, and the script removes its own directory when a fetch fails.
They used to stay in the system temp directory. A tree fetched by a session that
quit before the PR closed still stays there.


## dnbg-workflow 2026.10.42 — 2026-10-16

In an issue-set review, when a fix for one issue's finding edits another issue
that was already `READY`, `issue-workflow` now gives the note the author posts
there: the finding that caused the edit, the section that changed, and
`No blocking findings were open here.` The author posts it before the response
on the finding's own issue and watches the edited issue too. `issue-reviewer`
treats any edit to a `READY` issue as a new round to verdict.


## dnbg-workflow 2026.10.41 — 2026-10-16

`git-workflow`'s self-review now points `/code-review` and its own `git diff` at the worktree's absolute path. A session whose working directory is another repo, as a dispatched author's often is, previously reviewed the wrong diff or none, since the branch does not exist there.


## dnbg-workflow 2026.10.40 — 2026-10-16

`git-workflow`'s self-review now skips the code-review tool for a diff made only
of prose no agent follows as instructions (a user-facing README, a changelog
entry), or only of a rename the issue fully specifies, as it already did for
data-only diffs. Prose that instructs an agent, such as a skill or a `CLAUDE.md`,
still counts as logic and still gets the full review. The PR says when the
review was skipped and why.


## dnbg-workflow 2026.10.39 — 2026-10-16

`reviewer` now tells the agent how to write batched shell reads that survive
zsh. Where the Bash tool runs zsh, a separator like `echo =====` or a path like
`"$SHA:src/x"` used to abort the whole batch and cost a round trip. Sessions
whose shell is bash are unaffected.


## dnbg-workflow 2026.10.38 — 2026-10-16

Picking up an issue now asks one question when the issue belongs to a project.
"Resolve" or "orchestrate" on a child of an open tracking issue offers to
orchestrate the whole project instead (recommended) or to address the issue on
its own, and "resolve" on a tracking issue offers to orchestrate it or stop.
The question comes before the claim, so nothing is claimed until you answer,
and it is skipped for an author an orchestrator already dispatched. Without an
operator to ask, it is posted on the issue as a `Delegated question:`.


## dnbg-workflow 2026.10.37 — 2026-10-16

The issue sweep after a merge now also covers the open issues that each closed
issue blocks, so a dependent issue stops asking for work the merge already
shipped. A swept issue someone else has claimed gets a comment naming what
shipped instead of an edit to its body.

Under `orchestrate` on a tracking issue, the author reports what its merge
shipped for each sibling, and the orchestrator applies it: itself to a child no
one holds, through the child's author to one in flight, and as a comment to one
held outside the run. The orchestrator also holds a ready child's dispatch
while any of its blockers is still in flight, so that sweep lands before the
child's author reads its body.


## dnbg-workflow 2026.10.36 — 2026-10-16

A design review of a tracking issue now re-runs each constraint's verification
when it is a single read-only command, such as a GitHub API or GraphQL read or a
search of the code, and blocks on a constraint whose result does not match its
claim. A constraint whose method is described in prose but names one such read
gets that read composed and run, with the query shown in any finding. The round
comment says which constraints were re-run and why the rest were not.


## dnbg-workflow 2026.10.35 — 2026-10-16

A tracking issue and its children now carry two visible handles for the
project they belong to: a `[<slug>]` title tag, chosen when the tracking issue
is filed and written into every child's title at decomposition, and a
`project:<slug>` label that the decomposition procedure mints and applies.
GitHub's sub-issue link shows only on issue pages; the tag reaches issue lists,
search, notification subjects and PR titles, and the label is what to filter on.

`git-workflow` puts the same tag on a PR that resolves a tagged issue, and
`issue-reviewer`'s set review reports a child missing the tag or the label.


## dnbg-workflow 2026.10.34 — 2026-10-16

An author working with no operator to ask, as under `orchestrate`, that finds
mid-implementation that the issue's design has to change now asks before
building the change, as a `Delegated question:` on the issue, instead of
building it and noting it in the PR description or beside its send-to-review
question. `orchestrate` triages a departure an author reports as already made
the way it triages a question, and answers it before dispatching the reviewer.

The delegated-mode eval gains a `departure` fixture that checks for exactly
this: `FIXTURE=departure tests/evals/delegated-mode/run.sh`.

An orchestrated author now pushes its branch and opens the draft PR at its
first commit, before the self-review, and pushes after each commit, so an
orchestrator restarted while the author works finds the work on GitHub instead
of starting over. Before, commits made before the self-review were lost to a
restart. The cost is CI running on the earlier pushes; sessions outside
`orchestrate` keep `git-workflow`'s order.

On the same machine, a restarted orchestrator also names the predecessor's
worktree in the author's dispatch prompt, so the fresh author continues there
rather than failing at `git worktree add` on the same branch.

Orchestrators, authors and reviewers now stop their background tasks by id
with the harness's task-stop tool, never with `pkill -f` or a pattern, which
had stopped another agent's watch on the same PR.


## dnbg-workflow 2026.10.33 — 2026-10-16

Decomposing a tracking issue now marks the decision-log rows the spec review
and the acceptance produced `applied` when it files the children, and a set
review response that applies a row marks it the same way. Before, those rows
reached `orchestrate` at `decided`, where each one read as a design change
still to sweep across every child. `orchestrate` also no longer sweeps a row
the body and children already carry: it marks the row `applied` and says so
in one comment on the parent. The set review flags a parent whose filing left
a row at `decided`.


## dnbg-workflow 2026.10.32 — 2026-10-15

PR, merge and issue watches no longer get stopped silently in headless
`claude -p` sessions. Those sessions stop a background command after 10 minutes
unless it was given a longer Bash `timeout`, and a watch stopped that way prints
no result. Every skill now spawns its watches with `timeout: 7200000`, the
longest the harness allows. A watch window longer than about 105 minutes, such
as the six-hour merge wait, now runs as several shorter runs: each run returns
`IDLE` with `window_left=<seconds>`, and its re-arm line carries the rest of the
window.


## dnbg-workflow 2026.10.31 — 2026-10-15

`orchestrate` now launches the fresh session a branch-loaded acceptance run needs
itself, as a background headless `claude` process, rather than handing you the
command and waiting. Your part of such a run is only the merges. When that
session exits partway through, the orchestrator resumes it so the run still
reaches its merge and cleanup.


## dnbg-workflow 2026.10.30 — 2026-10-15

The cycle report under Summary, Observations, and Actionable now comes with the merge handoff, beneath the merge command, rather than after the merge. Deferred findings and follow-ups the reviewer raised are in front of you while you can still send the PR back for one more change.

After the merge, the report covers only what changed since the handoff (the cleanup, and anything that arrived late), saying "nothing new since the handoff" under a heading with nothing to add. An orchestrated author's handoff carries the same report, which the orchestrator relays unchanged.


## dnbg-workflow 2026.10.29 — 2026-10-15

A PR or issue watch now prints an `alive` line about once a minute while it
waits, so its background task output shows whether it is still running. Before,
a healthy watch and a dead one both left an empty output until the result line.
The result line and how to read it are unchanged.


## dnbg-workflow 2026.10.28 — 2026-10-15

`orchestrate`'s author and reviewer agents now carry the instructions every orchestrated dispatch shares — delegated mode, writing a retrospective when their part ends, and for the author never merging and what each turn ends on — so the dispatch prompts carry only what varies per dispatch. A review you run yourself with `reviewer` or `issue-reviewer` is unchanged.

The `issue-reviewer` that `orchestrate` dispatches to re-review issue bodies after a design change now writes a retrospective too, filed under the parent issue.


## dnbg-workflow 2026.10.27 — 2026-10-15

Claude Code's agent panel now shows which of `orchestrate`'s agents is the author
and which the reviewer. Both used to render as `dnbg-workflow:orchestrated-…`,
with the role truncated away. They are renamed to
`dnbg-workflow:author-orchestrated` and `dnbg-workflow:reviewer-orchestrated`.


## dnbg-workflow 2026.10.26 — 2026-10-15

Fixed PR watches going blind on a pull request with a lot of review text. Once
the reviews and comments passed the operating system's argument-size limit
(128 KB for one body on Linux, 1 MB in total on macOS), every watch tick failed
with `reason=pr-view-shape` and the watch could no longer see the PR.


## dnbg-workflow 2026.10.25 — 2026-10-15

Fixed an orchestrator and its subagents overwriting each other's PR
descriptions. They share one scratchpad directory, so two agents drafting a
body at the same chosen name, such as `pr-body.md`, could publish one PR's
description onto another. Every skill that writes a PR description, issue body,
comment or review through a file now has it created with `mktemp`, and a test
checks the skills' body-file commands for it.


## dnbg-workflow 2026.10.24 — 2026-10-15

The PR watch no longer reports a failing check from a superseded workflow run.
When a second run starts on the same commit (marking a PR ready does this), the
first run's checks stay on the commit. The watch used to read them, so it could
name a check that was green or still running in the live run, and list one name
twice. It now reads only the newest run of each check. A cancelled check is no
longer counted as a failure.


## dnbg-workflow 2026.10.23 — 2026-10-15

`orchestrate` no longer watches the issue it drives. Every event it acts on already
reached it as a subagent's report or as your answer in chat, so the watch's
wakes on review rounds, progress comments, and the author's own PR bought
nothing and brought the 40-wake restart closer. The orchestrator now waits on
its subagents alone.

One case changes for you: when an author's merge watch gives up after six hours
and the orchestrator relays the "still needs merging" reminder, tell the
orchestrator once you have merged, and it runs the author's post-merge cleanup.

`watch-issue.sh` drops its `orchestrator` role and refuses `--role=orchestrator`
with `reason=bad-args`; the `comments=` and `overflowed=` result fields went
with it.


## dnbg-workflow 2026.10.22 — 2026-10-15

`orchestrate` now dispatches its author and reviewer as this plugin's own agents,
`dnbg-workflow:orchestrated-author` and `dnbg-workflow:orchestrated-reviewer`,
which keep their prompt cache for an hour instead of five minutes. An agent that
resumes after a long review round, CI run or merge wait no longer re-sends its
whole transcript uncached. Writing to the 1-hour cache is billed at a higher rate
than the 5-minute one.

This relies on an experimental Claude Code agent option. A
`subagentPromptCacheTtl` setting or `CLAUDE_CODE_SUBAGENT_PROMPT_CACHE_TTL`
overrides it, and a Claude subscription in overage stays at five minutes.


## dnbg-workflow 2026.10.21 — 2026-10-15

An acceptance criterion met by a run, such as an eval or a live exercise, now
names the paths whose change invalidates the run, so a later commit outside them
no longer means running it again. Authors run such criteria before sending the
PR to review and ask early for any part the operator must do. Reviewers grade
the recorded run against those paths, and approve conditionally, with an
observation, when the only thing left is an operator action outside the PR.

When a tracking issue is decomposed, each end-to-end criterion met by a run
names who records it. The orchestrator runs any criterion that only a main
session can run, and the author records it. A reviewer watching an issue no
longer reports the same merge twice.


## dnbg-workflow 2026.10.20 — 2026-10-15

Fixed the issue body diff failing on an issue with a long edit history, which
is the usual state of a tracking issue. `issue-reviewer` and `orchestrate`
got an error and no diff once the past bodies outgrew the system's limit on
command arguments; they now get the diff like on any other issue.


## dnbg-workflow 2026.10.19 — 2026-10-15

Fixed the issue watch silently ignoring a PR to exclude when it was given as a
number (`286` or `#286`) rather than its full URL. The watch then woke on that
PR anyway. It now refuses to start, saying its arguments were bad, and
`orchestrate` treats that refusal as its own command to fix and re-run rather
than an authentication problem.


## dnbg-workflow 2026.10.18 — 2026-10-15

`git-workflow`'s self-review now says the code-review tool may finish in the
background, and that the PR waits for its result. A dispatched author that ends
its turn to wait says so, and `orchestrate` reads that as a wait instead of
prodding the author toward opening the PR early.

A diff of only generated or data files now skips the defect pass, with the skip
and its reason stated when the PR is announced and in its description. Size
alone does not qualify, and config a program acts on counts as logic.


## dnbg-workflow 2026.10.17 — 2026-10-15

Fixed the issue-creation hook blocking every `gh issue create` from a subagent
that had loaded `issue-workflow`, which stopped `orchestrate`'s author agents
from filing follow-up issues. The hook now checks the subagent's own skill
loads, so a subagent is allowed once it has loaded the skill and blocked until
then, whatever the main session loaded.


## dnbg-workflow 2026.10.16 — 2026-10-15

Picking up an issue, reviewing one, and handling review rounds and merges no
longer depend on reading a reference file the harness cuts off partway. The
longest ones were split into shorter files, each read whole at the step that
needs it, so an agent no longer acts on the first half of an instruction whose
second half it never saw.


## dnbg-workflow 2026.10.15 — 2026-10-15

An orchestrator running a tracking issue now appends decision-log rows and
friction-log bullets with one script call instead of fetching, hand-editing and
rewriting the whole parent body. The script confirms the write survived a
concurrent edit, retries when it didn't, never adds a line twice, and reports the
body's length for the archive threshold.


## dnbg-workflow 2026.10.14 — 2026-10-15

Fixed a first watch that could never fire. Every skill armed its first issue or
PR watch from the clock, so a reply, verdict or comment posted while the agent was
still finishing its own step fell before the watch's start and was never seen. The
agent then waited out the whole window. A first watch now starts from the time of
the agent's own last action, and when another party may already have acted, the
skills say to read the issue before waiting on it.

The issue watch has two new options. One picks which events wake it: comments,
linked PRs, body edits or closing. The other names further logins to ignore. The
existing roles behave as before. Every result the watch can be re-armed from now
also carries the next run's settings as fields, so a script can continue a watch
without parsing the printed command.


## dnbg-workflow 2026.10.13 — 2026-10-15

A tracking issue now resolves the way a plain issue does. When its last child
closes, `orchestrate` authors the closeout PR itself: the as-built design doc,
the friction log's dispositions (still filed only after you approve their text),
and a recorded run for any end-to-end criterion no child ran. The PR carries
`Closes <tracking issue URL>`, and its merge closes the tracking issue.

The whole-project review now happens on that PR, as one review grading every
end-to-end criterion, instead of as a verdict comment on the tracking issue that
had to come back `ACCEPTED` before closeout could start. There is no longer a
"close out" command to give: an orchestrator restarted on a project whose
children are all closed picks up the closeout PR where its predecessor left it.


## dnbg-workflow 2026.10.12 — 2026-10-15

Fixed `orchestrate` telling its author to continue an unrelated PR on start or
restart. Every open PR that mentioned the issue was taken for the issue's own
work, including a PR in another repo that only cited it. Now only a PR that
closes the issue, or a multi-repo sibling tagged with the closing PR's branch
name, is handed to the author; any other is named to you instead. PRs found at
start no longer wake the orchestrator's issue watch the moment it is armed.


## dnbg-workflow 2026.10.11 — 2026-10-15

`orchestrate` no longer watches the PR. It dispatches the reviewer when the
author ends its turn with the PR URL, and treats the author's final report as
the merge signal, so a run wakes less often. When the review is clean, the
author ends its turn with its merge handoff and the orchestrator relays it
as written: the command in a fenced block, the author's report beneath, plus
the reviewer's verdict and SHA. It no longer rewrites the command or holds it
until checks finish.

The orchestrator also stops checking the issue against the tree before
dispatch, since the author's pickup review does that, and no longer edits the
body of the issue it is resolving: it sends each answer to the author, in the
dispatch prompt when the answer came first, and the author writes it into the
body. The scheduled hand-over to a fresh session after 40
wakes now applies to single-issue runs too.


## dnbg-practices 2026.10.1 — 2026-10-15

`coding-practices` now loads at well under half its former size. The body is
an index of rules, each with a stable ID (`C10`, `V3`) that a review finding can
cite instead of restating the rule. The long form moved to references the body
points at, each with the trigger for opening it: the comment bar case by
case, the test for prose that instructs an agent, and the design argument
behind extracting, unifying, and logging. A session that never touches a
comment or a skill file never pays for those.

The skill no longer directs you to the Context7 MCP server for library docs.
The rule is now the general one: read the installed source or fetch current
docs rather than writing a call from memory.

Rules that changed in the pass: the "rule of three" is gone; the test is
whether unifying removes a copy or adds flexibility for an absent requirement.
The emphasis "budget" is now a severity test a marker passes or is removed. A
changed test assertion now needs a stated reason in the PR. Code that cannot be
tested without standing up something unrelated is named as a design signal.


## dnbg-workflow 2026.10.10 — 2026-10-15

The always-on "Verify before asserting" rule no longer names the Context7 MCP
server. It now says to read the source or fetch current docs, which is what the
rule asked for all along on a machine without that server configured.


## dnbg-workflow 2026.10.9 — 2026-10-14

Orchestration is now documented end to end in the README. "How you use it" shows
one session orchestrating a single issue, with a recording, and then a whole
project run from a tracking issue: the design reviewed as a spec, decomposed into
child issues, the set checked against the design, the children orchestrated in
dependency order, and the project closed out. It names the three points where
you are needed: approving the design, answering escalations, and merging.

The configuration guide now covers the `retrospective_dir` option.


## dnbg-workflow 2026.10.8 — 2026-10-14

`orchestrate` now drives a tracking issue, not only a single issue. Point it at a
tracking issue and it works through the sub-issues in dependency order, up to
three at a time. It claims each one before dispatching an author and a reviewer
to it. A sub-issue waits while a blocker is open, while someone else holds it,
or, in a project that uses spec review, until its latest review reads READY.

Answers and escalations are logged in the parent's decision-log table as well as
on the child. A decision that changes the design is applied right away: the
orchestrator edits the parent, updates the children that cite what changed,
re-runs their spec review, and tells any agent working on them. It flags
problems that span several children, such as two questions about the same
requirement or the same review finding on two PRs. When every child is closed,
it hands the project to the reviewer's whole-project review and stops on that
verdict.


## dnbg-workflow 2026.10.7 — 2026-10-14

`orchestrate` now ends every run with retrospectives: the author, the reviewer
and the orchestrator each write a short local file on what slowed them down,
what a skill got wrong, what they worked around, and what they wished they could
have asked. They go under `~/.claude/dnbg-retrospectives/<owner>/<repo>/`; set
the new `retrospective_dir` option from `/plugin` to keep them elsewhere.

New `process-review` skill: say "review the retrospectives" and it reads a batch,
reports the patterns that recur with counts and quoted examples, and drafts
upstream issues for the ones the plugin is to blame for. Nothing is filed until
you approve the exact text.


## dnbg-workflow 2026.10.6 — 2026-10-14

New `orchestrate` skill: say "orchestrate the resolution of <issue URL>" and the
session claims the issue, dispatches an author and a reviewer as subagents, and
drives them to a merged PR. It answers the author's questions that the issue's
own body settles, brings you the rest, and records every answer on the issue as
a `Decision log:` comment. A restarted orchestrator picks up from the issue
alone, after asking you to confirm its predecessor is gone. Tracking issues with
sub-issues are not orchestrated yet.

Claiming an issue, and checking whether it is already someone else's, is now one
script call in `issue-workflow` rather than several hand-typed commands. The
claim marks themselves are unchanged.


## dnbg-workflow 2026.10.5 — 2026-10-14

Skills now know what to do when they need an answer and nobody can give one. An
agent without `AskUserQuestion`, as in any subagent, posts the question as a
comment opening with `Delegated question:` on the issue it is working (or the PR,
when there is no issue) and ends its turn with the question as its report. It no
longer improvises or picks silently. An answer the dispatcher gave in advance,
such as "send it to review when done", is used instead of asking.

This replaces the "unattended" branches, which keyed on what the operator had
said rather than on anything an agent can detect. The reviewer no longer takes
"wait until ready" on a draft, and `issue-reviewer` no longer takes the spec
review on an ambiguous request, without being told to.


## dnbg-work-summary 2026.10.1 — 2026-10-14

A recap requested by another agent, with no `AskUserQuestion` to ask its
questions with, now uses the defaults the skill recommends and says which it
took. Where there is no default (an open audience or format, or no `owners`
setting), it stops and reports the question instead of guessing.


## dnbg-workflow 2026.10.4 — 2026-10-14

`reviewer` can now review a tracking issue as a whole project. Pointed at an issue with sub-issues, it waits until every child is closed, then grades the merged work against the tracking issue's end-to-end acceptance criteria. It posts one verdict on the tracking issue, `ACCEPTED` or `CHANGES REQUESTED`, which names every criterion.

New closeout procedure: say "close out <tracking issue URL>" once that verdict is `ACCEPTED`. It writes the as-built design to `docs/design/` through one PR, turns each friction-log entry into a follow-up issue or an explicit drop, and closes the tracking issue with a link to the doc. Until the orchestrate skill ships, give the agent the path `dnbg-workflow/skills/orchestrate/references/closeout.md`.


## dnbg-workflow 2026.10.3 — 2026-10-14

`issue-reviewer` can now review a tracking issue together with its sub-issues. It reads the whole set in one call, and checks it against the design for more problems: a requirement that no child covers and the parent hasn't marked end-to-end or deferred; a child that needs another child's output but isn't marked blocked by it; and a child whose approach contradicts the design section it cites. A finding that the design itself should change goes on the tracking issue. The expected fix is an edit to that issue's body plus a decision-log row, not edits to the children.


## dnbg-workflow 2026.10.2 — 2026-10-14

`issue-workflow` can now decompose an accepted tracking issue into child issues.
It covers grouping requirements into children, the lines each child carries to
say what it covers and depends on, keeping every child's criteria runnable at its
own merge, and filing the children as GitHub sub-issues with blocked-by
relationships. Setting those relationships is safe to re-run after a partial
failure. It refuses to move an issue that already belongs to another parent.


## dnbg-workflow 2026.10.1 — 2026-10-14

`issue-reviewer` now reads a later round's changes from the issue's own edit
history on GitHub, rather than from a copy of the body it had to keep itself. A
round no longer depends on the session that wrote the last one still holding that
copy. The same history is available to you: `scripts/issue-diff.sh` in the
`dnbg-workflow` plugin prints a unified diff of an issue's body between two times.

New: a shape for **tracking issues** — an issue whose body is a project's design
and the parent of the issues that implement it. `issue-workflow` now describes
its sections, stable `C#`/`R#`/`D#`/`Q#`/`A#` IDs, decision and open-question
formats, decision and friction logs, and what makes a design accepted.

`issue-reviewer` gains a design mode: reviewing a tracking issue's body also
checks that requirements are checkable, every decision has a rationale and a
reversal condition, every open question has a default, end-to-end criteria
exist, and every cited ID resolves. The round comment names the mode and lists
each check it ran.


## dnbg-workflow 2026.9.1 — 2026-09-13

Before asking whether to send a PR to review, the author now self-reviews the
branch: alongside re-reading the diff against your coding standards, it runs
`/code-review` over the branch and fixes what that finds. When it announces the
draft PR, it tells you which findings it declined and why.

The review runs at whichever `/code-review` effort level you last typed, but
never `ultra`.


## dnbg-workflow 2026.8.63 — 2026-08-20

A new `issue-reviewer` skill reviews an issue **body** — before anyone picks the
issue up — rather than reviewing the work that resolves it. It checks the body
against the tree, judges whether a cold resolver could finish it, and posts a
verdict per issue per round under the reviewer bot until the review converges.
Hand it several issues at once and it also reports what only the set shows: two
issues claiming the same work, one that depends on another scheduled later, work
nobody owns. Answering such a review is covered by `issue-workflow`.

"Review this issue" used to mean only one of these. `reviewer` claimed the
phrasing, so asking for the other silently got you a review of the PRs instead —
or an open-ended wait for PRs that did not exist. Both skills now route on how you
phrase it and ask when it is genuinely ambiguous.

## Migration

The reviewer bot now needs permission to write issues. A newly created one gets
it; a bot you set up earlier does **not**, and reviews of issue bodies cannot post
until you add it — PR reviews are unaffected. Follow **Repair / rotate** in
`reviewer-setup`, and note that a permission added to an App stays pending until
each installation accepts it.


## dnbg-practices 2026.8.7 — 2026-08-17

`coding-practices` now names more comment cases to delete: a comment confirming
what every competent reader already assumes, a warning about what breaks if the
code changes, and — the one that survives a standards pass today — such a warning
where a test already fails on the change it warns against.

"Write the why, not the what" is reworded so it no longer reads as a ban on a
short statement of what a block is for.


## dnbg-workflow 2026.8.62 — 2026-08-16

Fixed the PR watch silently dropping a review that arrived while you were
pushing a fix. `git-workflow` told you to re-arm the watch with a fresh clock
reading after a push, and anything the reviewer posted between the previous
watch returning and the new one arming was filtered out for good — not
deferred. It now says to re-use the line the watch printed and change only the
head.

Also fixed the watch staying quiet about a red build on the commit you just
pushed, when that check was already red before the push. Check results belong to
the commit they ran on, and the watch was matching them by name alone — so the
second failure looked like the one you had already been told about.


## dnbg-workflow 2026.8.61 — 2026-08-16

Reviews from the `reviewer` bot were not counting. GitHub does not let a review
from an App that lacks write access to repository contents affect a pull
request's approval state — so on a repo that requires an approval the bot could
never satisfy it, and threads it opened could not be resolved. The review
appeared on the PR, read correctly, and did nothing. It asks for that access
now, and `reviewer-setup` grants it when it creates an App.

Setting up a reviewer also checks what the App was actually granted, and says
what is missing and how to fix it if anything is. An App holding extra
permissions for other purposes is fine.

**This widens what a leaked reviewer key can do.** It could already read private
source on every repo the App is installed on; it can now write there too, and
merge. That is the cost of the bot's reviews counting, and GitHub offers no
narrower permission for it — so the repo list you install on is the only lever.
`SECURITY.md` covers it.

## Migration

**An App created before this release keeps its old permissions.** GitHub fixes
them when the App is created, so re-running the setup will not change one. Add
*Contents: Read and write* under your App's permissions, then accept the pending
request on each installation — the grant does nothing until you do.
`reviewer-setup`'s **Repair / rotate** section has the steps. If you skip this,
the reviewer will tell you the next time it runs.


## dnbg-workflow 2026.8.60 — 2026-08-16

Fixed a mergeable PR reporting as un-actionable on any repo with pre-receive
hooks — GitHub reports that state separately, and it was read as one nothing
recognises.

Merge state now distinguishes "mergeable", "ask again in a moment", and "GitHub
changed its API", where all three previously wore one answer. Only the last needs
a person.


## dnbg-workflow 2026.8.59 — 2026-08-16

Watching a PR is now a single wait from open through merge. The author's session
previously swapped between two watchers, and a reviewer who posted findings
*after* approving landed in the gap between them and was never reported.

Issues can now be watched for conversation — a comment, a body edit, a linked PR
appearing, or the issue closing — rather than only for a PR showing up. Several
issues ride one watch.

A check that stops passing now wakes the watch, instead of being noticed
whenever something else happened to.


## dnbg-workflow 2026.8.58 — 2026-08-15

Issues your agent files no longer argue for their own scope — why this is one
issue and not three, why it isn't a duplicate. Ordering constraints that
argument tended to carry are kept, attached to whatever they constrain.


## dnbg-workflow 2026.8.57 — 2026-08-15

A review run entirely through the GitHub API no longer loads its worktree-cleanup
instructions at the end, which cost context on every review to say there was
nothing to clean up.


## dnbg-workflow 2026.8.56 — 2026-08-15

The end-of-cycle report no longer pads its **Actionable** section. An item earns
a place there by naming a concrete next step and where; doubt now resolves toward
Observations. An empty section is a normal outcome of a clean cycle and simply
says so.

Applies to both reports — the reviewer's when the PR closes, and the author's
after a merge.


## dnbg-workflow 2026.8.55 — 2026-08-15

PR descriptions keep a measurement the argument rests on, bounding what it does
and does not establish, rather than cutting it to avoid an unearned claim.


## dnbg-workflow 2026.8.54 — 2026-08-15

PR descriptions claim less. A detail earns its place by changing what a reviewer
does, not merely by being true — a number that scopes the diff stays, a number
that only describes the work goes. Where a review finding's whole remedy is
editing prose that ships, the claim is cut rather than corrected, and `reviewer`
raises it that way.


## dnbg-workflow 2026.8.53 — 2026-08-15

Warning markers across the plugin are down to the ones that mark a genuinely
silent failure, so the remaining ones carry weight again.


## dnbg-practices 2026.8.6 — 2026-08-15

`coding-practices`' rule against counting a list you are introducing now covers
the case where the count scopes a *subset*. "These three carry a handoff" above a
list of seven is a count doing two jobs, and deleting the number leaves "these",
now claiming all seven — so name the members instead.


## dnbg-workflow 2026.8.52 — 2026-08-15

`git-workflow` is restructured along the path a change actually walks, and the
always-loaded part drops from about 10,000 words to 2,600. The review-round and
merge instructions load at the point each one binds, so a session that opens a
draft PR and stops there never pays for them.

Post-merge cleanup now travels with the merge rather than staying in the opening
flow, so a session told a PR merged reaches it cold.


## dnbg-workflow 2026.8.51 — 2026-08-14

A review round now arrives complete. The watch used to print comment bodies
without the threads or the diff, so it read as a finished round while carrying
most of one — a caller could act on it and be wrong, and a caller who fetched the
rest anyway paid for every body twice. It now hands over the exact command that
assembles the whole round, and `reviewer` runs it.


## dnbg-practices 2026.8.5 — 2026-08-14

`coding-practices` sharpens two rules about detail that costs more than it earns.

**Agent-facing prose gets a test for when rationale earns its line.** A
`SKILL.md`, rules file, or `CLAUDE.md` has two readers and charges one: the agent
loads every line on every run, the editor opens the file once. A *why* that
decides a case the instruction doesn't enumerate stays; a *why* that only defends
the instruction against a future editor belongs in the PR.

**A comment that counts the list it introduces** is now called out — the list
counts itself, and any added item silently falsifies the number.


## dnbg-workflow 2026.8.50 — 2026-08-14

`git-workflow` adds a step between committing and pushing: re-read your own diff
against the standards you loaded, with those files reopened rather than recalled,
and fix what you find before pushing.


## dnbg-workflow 2026.8.49 — 2026-08-14

Fixed a force-push carrying a standing approval onto the rewritten commit, so a
tree nobody had reviewed reported as approved. Both skills now check when the
approval was given against when the commit at HEAD was created.

Expect one extra review round after a rebase, including a rebase that only
inherits already-reviewed content. The reviewer re-verdicts unprompted on any
HEAD move, so the fresh approval arrives on its own.


## dnbg-workflow 2026.8.48 — 2026-08-14

Fixed two ways a reviewer silently lost events while watching a PR. Both looked
exactly like a quiet PR, which is what made them worth stating: re-arming a watch
with a freshly read clock opened a window nothing observed, and nothing said the
issue-scoped wait is a singleton, so a session could arm a second one alongside
the first.

Reviews cost fewer calls. Independent probes go in one call rather than a
sequence, a check needing the same field across many PRs or issues is one query
instead of a loop, and reading a repo's tree gains a middle gear between fetching
files one at a time and checking the whole thing out.

Between watch cycles a reviewer now reports a status line rather than restating
the review. The full report is owed once, when the PR closes.

None of this changes what a reviewer checks or concludes.


## dnbg-workflow 2026.8.47 — 2026-08-13

Reviews carry fewer non-blocking notes. Each minor observation an author acts on
moves HEAD, which correctly costs a fresh verdict, a fresh CI run, and often a
fresh round of notes about the fix — so an observation now has to earn its place
in the review body. Pacing is handed over as a sentence ("none of this needs a
round before merge") rather than a section headed "Non-blocking".

Nothing is removed from what a reviewer checks. The bar governs what gets
published, not what gets run.


## dnbg-workflow 2026.8.46 — 2026-08-13

`reviewer` is restructured along the review timeline, and the always-loaded part
drops from 860 to 633 lines — the watch, re-review and worktree instructions load
at the point each one binds.

**Loading the coding standards is now the review's first step**, ahead of reading
the diff, and the PR's repo decides which standards apply rather than your
working directory. A reviewer working remotely previously met nothing telling it
to load them at all.


## dnbg-workflow 2026.8.45 — 2026-08-13

Each review round is one call now, on both sides of the cycle: the round's diff,
the new activity, the standing verdict and every unresolved thread come back
together, where each side previously ran a sequence of reads that could be half
performed. The clean-review path also reads the approving review's body, so CI
triage or scope notes a reviewer left in an approval stop being re-derived from
scratch.


## dnbg-workflow 2026.8.44 — 2026-08-13

A review reaches you roughly half a minute sooner. The author's watch was waiting
out a coalescing window sized for an author's burst of separate actions; a
reviewer files its verdict and inline comments in a single write, so there was
nothing to coalesce.


## dnbg-workflow 2026.8.43 — 2026-08-13

Tightened the reviewer's verification discipline, so a review is less likely to
publish a finding that isn't real or approve something it never checked. Reviews
now read the PR at its head commit rather than a local branch, read whole files
when the question is whether something is *absent*, and run probes under the
target's real shell and working directory.

Mechanical gates — a formatter, a JSON parse, a required changelog fragment — are
left to CI, with the reviewer's judgment spent on whether what those gates
accepted is accurate.


## dnbg-workflow 2026.8.42 — 2026-08-13

Fixed every review posting under your personal GitHub account instead of the
reviewer bot. The token was minted in a tool call of its own, and an agent
harness starts a fresh shell per call, so it was gone before any command could
spend it — silently, since posting as yourself succeeds on a PR you did not
write. Each posting block now mints the token alongside the command that uses it,
and the review reports the identity it posted under.


## dnbg-workflow 2026.8.41 — 2026-08-12

Naming a draft PR for review now recommends **waiting** until it is marked ready,
and an unattended run takes that arm. Draft is the author's signal that the work
is not yet endorsed for review.

The finished cycle is reported under three headings — **Summary** (what
happened), **Observations** (nothing to do), **Actionable** (each naming a
concrete next step) — with "None" under an empty one. Neither skill acts on its
own Actionable list; filing and fixing stay your call.


## dnbg-workflow 2026.8.40 — 2026-08-12

The version stamp is now opt-in and **off by default**. It was landing an
invisible `<!-- dnbg-workflow <version> -->` comment on PR descriptions, review
bodies, and issue claim comments — artifacts published under your name, in repos
you may share with people who never installed this plugin.

Turn it on with the new `version_stamp` option in `/plugin` (Configure →
dnbg-workflow).

## Migration
Nothing to do unless you want the stamp. If you were relying on it to trace a
published PR or review back to the prompt version that produced it, enable
`version_stamp`, or the stamps silently stop appearing on everything published
after this update. Artifacts already stamped keep theirs.


## dnbg-practices 2026.8.4 — 2026-08-12

`coding-practices` now names failures specific to prose that instructs an agent —
a `SKILL.md`, an always-on rules file, a `CLAUDE.md`: an argument made twice, the
inverse of a condition the section is already scoped by, a read an earlier step
could have carried, and a branch the deployment never reaches.

The file also meets those rules itself now, and is shorter for it.


## dnbg-workflow 2026.8.39 — 2026-08-12

New always-on rule, **Coding standards stack**: load every standard that applies
before writing or reviewing code — the repo's own, yours, and
`dnbg-practices:coding-practices` when that plugin is installed — and hold the
work to all of them, with the project's own winning any disagreement. Authoring
prose that instructs an agent counts as writing code for this.

Nothing loaded `coding-practices` before, and `reviewer` never mentioned
standards at all, so a verdict was judged against whatever the model happened to
bring.

## Migration
This takes effect on an installed machine as soon as the plugin updates — it
applies to every session. If your repo has standards you did *not* want applied
to agent-facing prose (`SKILL.md`, `CLAUDE.md`), say so in the document itself;
the rule reads them as code.


## dnbg-workflow 2026.8.38 — 2026-08-12

Asking `reviewer` to review a draft PR now stops and asks — **"Review it now"**
(recommended) or **"Wait until it's ready"**, which reviews once the PR is marked
ready — instead of noting the draft status and reviewing anyway.

The question is skipped when you have already answered it in your request. An
unattended run, where nobody is there to answer, takes the wait arm; a headless
run that wants a verdict on a draft says so in its prompt. Drafts *discovered*
while reviewing an issue are unchanged: still held back without asking.


## dnbg-workflow 2026.8.37 — 2026-08-12

Stopped assuming your repo has branch protection. On a repo with no required
checks nothing is ever reported as blocked, and a fully red build reported as
merely unstable — which `git-workflow` handed over as a plain "ready to merge".

You still get the merge command immediately, including while checks are running,
but non-passing checks are named alongside it and a build that has already failed
is no longer framed as ready.


## dnbg-workflow 2026.8.36 — 2026-08-12

Fixed a review that landed while no watch was running being lost for good. Pushes
were already caught by comparing state, but a verdict posted during a gap in
watching was invisible and the watch reported idle — which reads as a PR nobody
has looked at.

A verdict at the current commit now wakes the watch however long it has been
sitting there. Both skills pass what is needed, so this applies without anything
on your side.


## dnbg-workflow 2026.8.35 — 2026-08-12

The workflow skills and the hooks' shared library shed the narration of the
defects that prompted their rules — history the skills were carrying into every
session. Every rule, guard reference and escalation is unchanged.


## dnbg-workflow 2026.8.34 — 2026-08-12

Reviews, PR descriptions, and issue claim comments now carry the plugin version
that produced them, as an HTML comment that renders invisibly. Sessions started
against a broken install omit the stamp rather than guessing.


## dnbg-workflow 2026.8.33 — 2026-08-12

Three `gh`/`jq` blocks that skill prose asked the agent to run verbatim are now
real scripts, covered by shellcheck and tests rather than by nothing.

Three behaviours the prose described but nothing enforced are now enforced: a
verdict reversed at the same commit is not an approval, PR discovery that loses a
source says so instead of reporting an empty set, and the reviewer bot is matched
by the login GitHub actually returns.


## dnbg-workflow 2026.8.32 — 2026-08-12

`reviewer-setup` states its installation-permissions check once instead of twice,
so there is no second copy to drift.


## dnbg-work-summary 2026.8.4 — 2026-08-12

`work-summary` drops Slack composer trivia that had dated itself, keeping the
part you can act on: emoji shortcodes must exist in the workspace, and
Cmd-Shift-V is the fix when formatting doesn't survive a paste.


## dnbg-workflow 2026.8.31 — 2026-08-12

`git-workflow` and the always-on rules shed prose recording how they got here
rather than instructing — the loops that preceded the shipped watchers, the
incidents behind two rules, a consent procedure `issue-workflow` already spells
out. Every rule is unchanged, and each session loads less.


## dnbg-workflow 2026.8.30 — 2026-08-12

`issue-workflow` splits filing an issue from resolving one, so each session loads
roughly half of what it used to: a filer drops the 2,600 words on claiming and
freshness probes, a resolver the 1,200 on writing a good body.


## dnbg-practices 2026.8.3 — 2026-08-12

Skill descriptions are shorter. A description loads into every session whether or
not its skill fires, and these had grown into summaries of their own contents.
They now carry identity, triggers, and skips only, and nothing about when a skill
loads has changed.


## dnbg-workflow 2026.8.29 — 2026-08-12

Skill descriptions are shorter. A description loads into every session whether or
not its skill fires, and these had grown into summaries of their own contents.
They now carry identity, triggers, and skips only, and nothing about when a skill
loads has changed.


## dnbg-work-summary 2026.8.3 — 2026-08-12

Skill descriptions are shorter. A description loads into every session whether or
not its skill fires, and these had grown into summaries of their own contents.
They now carry identity, triggers, and skips only, and nothing about when a skill
loads has changed.


## dnbg-workflow 2026.8.28 — 2026-08-12

`reviewer` sheds prose that recorded its own development rather than instructing.
Every rule it surrounded is unchanged, and each review loads less.


## dnbg-practices 2026.8.2 — 2026-08-12

`coding-practices` now applies its bar for what a comment must not carry to prose
that instructs an agent — skill files, always-on rules, `CLAUDE.md` — and loads
when you are authoring that prose. Its trigger previously skipped "non-code
questions", so it never reached the sessions where skill prose gets written.


## dnbg-workflow 2026.8.27 — 2026-08-12

`reviewer`'s issue-scoped mode moves to a reference file, so a PR-scoped review no
longer loads the 2,100 words it never uses.


## dnbg-workflow 2026.8.26 — 2026-08-12

`reviewer` no longer files style nits as inline comments. An inline comment is a
review thread, and a thread blocks the merge outright wherever a repo requires
conversations resolved — so a nit filed on a line held the merge hostage while the
review body called it non-blocking.

Inline-vs-body is now decided on "would you hold the merge for it", filing a
thread goes with requesting changes so the verdict and the threads agree, and a
nit-thread that turns out to be the last blocker gets resolved.


## dnbg-workflow 2026.8.25 — 2026-08-11

The worktree hook's block message now names the file and the retry path correctly
when the repo is reached through a symlink — on macOS, anything under `/tmp`, and
any symlinked home or project directory. The path it told you to retry with was
previously a location that could not exist.

The gate itself is unchanged. Only the text you act on after a block was wrong.


## dnbg-workflow 2026.8.24 — 2026-08-11

`reviewer-setup` points at current documentation for the reviewer key's sources,
rather than a README section that no longer exists. The skill relays that pointer
to you when it sets the bot up, so the stale one was reaching users.


## dnbg-workflow 2026.8.23 — 2026-08-10

New always-on rule: when a script, hook, or procedure the plugin ships doesn't
cover your case, the agent finishes the task the narrow way, then tells you what
didn't fit and offers to report it upstream.

Filing is never agent-initiated. An issue against this project is published under
*your* GitHub identity to a repo you don't control, so it happens only if you ask
for it, is written from the generic case with nothing session-specific in it, and
is shown to you in full for approval before it is submitted. With no user present
to ask, nothing is filed.

The rule also states two things that were previously implicit: a hook that blocks
you is working as intended and should be satisfied rather than routed around, and
the installed plugin copy under `~/.claude/plugins/` is never a place to edit —
those edits are unreviewed and are destroyed by the next update.


## dnbg-workflow 2026.8.22 — 2026-08-10

The always-on rules now reach subagents, not just the main conversation. Any
subagent you spawned had never been told to work in a worktree, to reference
issues by full URL, or about any configuration override you had set.

This is a behavior change on an installed machine: subagents now see the rules
and act on them, and each spawn costs the tokens the rules occupy.


## dnbg-workflow 2026.8.21 — 2026-08-10

The workflow skills now state that they are GitHub-only and decline cleanly on
another forge, instead of running `gh` commands that cannot work and surfacing a
cascade of confusing errors.

What decides is the repo holding the work, not your working directory — so
picking up a GitHub issue from a GitLab checkout, or reviewing a GitHub PR from
one, works normally. A repo with no `origin` is not treated as a decline: it makes
no forge claim either way.

The README gains a support matrix naming every forge, and says which plugin ships
each skill and whether that skill needs a forge at all.


## dnbg-work-summary 2026.8.2 — 2026-08-10

`work-summary` now states that it recaps GitHub work specifically, and that it is
scoped to your GitHub account rather than to any repository.

The practical effect is a guarantee rather than a restriction: asking for a recap
of your GitHub week while sitting in a GitLab checkout — or in no repo at all — is
a supported request.


## dnbg-workflow 2026.8.20 — 2026-08-10

The issue-scoped wait now wakes on PRs that reference an issue without a closing
keyword, and the claim check sees them too. Both previously asked GitHub only for
PRs carrying a closing keyword.

A real resolving PR that linked the issue in prose therefore never woke the
watch: it ran its full window, reported idle, and then presented the issue number
as probably wrong — while the unreviewed PR could merge. The same gap made an
in-flight multi-repo change read as unclaimed the moment its closing PR merged,
so a second session could start work that was already half shipped.

A timeline source going blind is now reported rather than presenting as a quiet
issue.


## dnbg-workflow 2026.8.19 — 2026-08-10

Two of the workflow's mechanical choices are configurable from `/plugin`,
alongside `owners`:

| Setting | Default | Meaning |
| --- | --- | --- |
| `worktree_path` | `.worktrees` | Repo-relative directory worktrees are created in |
| `claim_label` | `assigned:agent-session` | Label an agent session applies when it claims an issue |

Set one and a note at session start says so, which the skills read as overriding
their defaults. Set neither and nothing changes. A rejected value falls back to
the default with the reason printed at session start rather than being silently
ignored — a worktree path has to stay inside the repo, and a claim label has to
start with `assigned:`, since that whole namespace is what the check for someone
else's claim matches.

What stays fixed, deliberately: PRs always open as drafts, the send-to-review
question and its option order, the sibling-PR title tag, and "only a human
merges".


## dnbg-workflow 2026.8.18 — 2026-08-09

`git-workflow` described the PR watcher's argument handling wrongly in three
places. All three are corrected; no behaviour changed.


## dnbg-workflow 2026.8.17 — 2026-08-09

The PR watcher no longer reports a push that never happened. An abbreviated
commit SHA could never match the full one GitHub returns, so a watch armed with a
short one reported a push within seconds of starting, with nothing pushed —
`reviewer` read that as a delta to re-review and `git-workflow` read it as the
author pushing, and neither could tell it from the real thing.

A short SHA is now refused outright. Both skills already passed the full one.


## dnbg-workflow 2026.8.16 — 2026-08-09

Issue claims use the label `assigned:agent-session` instead of
`assigned:claude-code`, and the claim comment names the claiming session.

Naming the session turns a question that was previously undecidable — is this
claim my own earlier mark, or a sibling session's? — into a comparison. Only an
exact match licenses proceeding, so any claim that can't be positively accounted
for still stops and asks. The practical gain is unattended runs, which previously
had to stop on *every* claim from your own account, including their own.

**Claims already on your issues keep working and need no cleanup.** The pickup
check matches the whole `assigned:*` namespace, so an issue carrying the old
label is still detected as claimed. There is no relabeling script and none is
needed.


## dnbg-workflow 2026.8.15 — 2026-08-09

The reviewer bot's private key can now come from a secret manager or the
environment instead of a plaintext file, and its directory is hardened.

The key is resolved from the first source that yields one:

1. `DNBG_REVIEWER_PRIVATE_KEY` — the PEM itself.
2. `DNBG_REVIEWER_PRIVATE_KEY_COMMAND`, or `private_key_command` in
   `config.json` — a command whose stdout is the PEM (`op read`, `pass show`,
   `security find-generic-password -w`, `secret-tool lookup`, `vault kv get`,
   `sops -d`).
3. `~/.config/dnbg/reviewer/private-key.pem` — the existing default, unchanged.

Route 1 paired with `DNBG_REVIEWER_APP_ID` needs no config file or PEM on disk at
all, which makes running the reviewer in CI possible for the first time. A key
from route 1 or 2 is never written to disk — it goes through a pipe rather than a
temp file, so a crash cannot strand it.

The key command is read only from your user config or the environment, never from
a repository. Nothing reads config from the working directory.

## Migration
Minting now refuses to run against a group- or world-writable config directory or
key file, the way `ssh` refuses an over-permissive private key. If yours is loose
it will stop and tell you; fix with `chmod go-w ~/.config/dnbg/reviewer`, or
re-run the setup, which now tightens the directory to `0700` over an existing
one.


## dnbg-workflow 2026.8.14 — 2026-08-09

`git-workflow` now handles a watcher that returns nothing. Both of its watch
loops treated a killed watcher as indistinguishable from a quiet one — which
matters most on the merge watch, which runs for hours while you are away, where a
kill could swallow the merge and skip the post-merge cleanup entirely. Both now
re-read the PR's real state rather than trusting the watcher's silence.

A watcher's trace also records its own arguments, so a stray trace says which PR
it was watching rather than only that a watch died.


## dnbg-workflow 2026.8.13 — 2026-08-09

**The issue-creation gate no longer blocks commands that merely talk about
creating an issue.** It matched the phrase anywhere in a command string —
including inside a quoted argument or a heredoc body, where it is text rather
than a command — so any command whose payload discussed issue creation was
blocked. Review bodies, commit messages and issue text are exactly the payloads
most likely to do that.

The gate now requires the phrase to be in command position. Genuine invocations
are unaffected, including ones that follow another command.


## dnbg-workflow 2026.8.12 — 2026-08-09

The PR and merge watchers can now explain their own death, and three ways a watch
could go silently blind are fixed.

**Tracing, on by default.** Both watchers record a line per poll, per signal, and
at exit, under `${TMPDIR:-/tmp}/dnbg-watch/`, swept after three days.
`WATCH_LOG=<path>` redirects it and `WATCH_LOG=off` turns it off, after which
nothing is installed and nothing is spent. A killed watch otherwise leaves no
evidence anywhere: its one result line is written at exit, so it produces an
empty output file, and macOS records ordinary process signals nowhere.

Fixed, each of which previously left a watch running and reporting something
plausible but wrong:

- **Replies behind a page of older comments were invisible.** On a PR with more
  than 30 inline comments, every new reply sat on a page the watch never fetched.
  It saw only history, never woke, and idled out looking healthy — most likely to
  bite on a busy PR with several reviewers.
- **An API error body passed the shape gate.** It is well-formed JSON, so it was
  accepted with an empty state, and the watch ran its whole window against it and
  reported idle on a PR that had already closed.
- **A zero poll interval was accepted and spun**, turning the watch into a busy
  loop that could exhaust the hourly API budget in under a minute and leave it
  blind behind rate-limit failures for the rest of its window.

Also on the shipped path, whether or not you enable tracing: a watch now takes a
termination signal while napping instead of deferring it for up to a full poll
interval.


## dnbg-workflow 2026.8.11 — 2026-08-09

The plugin now tells you when its enforcement gates are not actually running.

Both blocking hooks parse their input with `jq` and resolve repositories with
`git`. If either is missing they fail *open* — the edit proceeds, you get a `hook
error` notice naming the missing binary, and **Claude never sees that notice**,
so the agent works as though the worktree and issue gates were live. On a machine
without `jq`, that state was permanent and effectively invisible.

A dependency preflight now runs at session start and prints a warning naming the
missing binary and what it disables — once per session, and to you *and* Claude.
Missing `jq`, `git` and `gh` are reported separately, because they break
different things.

**Nothing new blocks.** The gates keep failing open, deliberately: a gate learns
which repo an edit targets by parsing its payload, so with no parser it cannot
tell a covered repo from any other, and the only reachable "fail closed" would
block every edit on the machine. The silence was the defect, not the fail-open.

The README gains a **Requirements** section listing the binaries the plugin needs
and what degrades without each, a documented Claude Code floor of **v2.1.207**,
and an honest platform statement: macOS and Linux are exercised, Windows/Git Bash
is untested and not claimed.


## dnbg-workflow 2026.8.10 — 2026-08-08

Both background watchers now measure time in **laptop-open seconds** and share
one poll curve.

- **A suspended machine no longer burns a watch.** Closing the lid overnight used
  to retire the merge watcher's whole window, so it woke to an already-blown
  deadline and reported "watched the full window, no merge" having never once
  looked. Suspended time is now discounted from both the window and the poll
  interval, and a watch comes back at its 10-second floor — fastest at exactly the
  moment you have reopened the machine.
- **New poll curve, shared by every watch:** 10s at the start, easing to 30s over
  half an hour, a minute by the 90-minute mark, then 5 minutes flat. Whatever you
  are waiting for usually happens in the first few minutes and nearly always
  within the hour, so the wait is short when it matters and cheap when it
  doesn't. Tunable via `POLL_CURVE`.
- **A short outage no longer ends a watch.** Declaring the watch broken now needs
  both a run of failed ticks and a few minutes of awake time.
  Lid-open-then-reconnect was previously the likeliest way to lose a watch on a
  healthy PR.


## dnbg-workflow 2026.8.9 — 2026-08-08

**The reviewer no longer re-runs the project's test suite.** A local run
reproduces the author's environment rather than CI's, so on a timing- or
load-sensitive defect it argues "flaky, ignore it" — the wrong verdict. It reads
the check results instead, and never waits for or polls CI. Reproducing one
doubted claim under instrumentation is still permitted, triggered by doubt about
a specific claim rather than by a red check.

It also reads less of each file, and a re-review reads only the changes the prior
verdict did not cover.

Judging test coverage by *reading* tests is unchanged; the restriction is
narrowly about executing them.


## dnbg-workflow 2026.8.8 — 2026-08-08

The reviewer now re-posts its verdict whenever new commits land past the commit
its standing approval is attached to, even when the verdict is unchanged. It
previously stayed silent on a change it judged trivial, which left the approval
pointing at an older commit while GitHub's merge box showed an unqualified green
check — and left the author's watch waiting for a signal the reviewer had been
told not to send.

Both skills now answer "is HEAD approved?" by checking the latest verdict
directly, rather than inferring it from the repo's *Dismiss stale pull request
approvals* setting. That setting is meaningless where no approval is required —
the default on a personal repo that gates on CI — so the inference produced
confidently wrong answers in both directions. Nothing reads branch protection any
more, which is one less call that needs admin.


## dnbg-workflow 2026.8.7 — 2026-08-08

The PR/issue watcher no longer reports a broken watch as a quiet one. If a poll
source fails repeatedly it says so, and both skills stop and tell you to check
`gh auth status` rather than re-arming into the same failure forever. Previously
a watch that never once reached GitHub ran out its window and printed the same
idle result a genuinely calm PR prints.

A quieter version of the same bug is fixed too: a failed thread-replies query
read as "no new replies" while the main poll kept succeeding, so the watch looked
healthy and was partly blind.

Polling is a curve rather than a fixed 30s. It starts at 10s so a reply lands
almost immediately, holds 30s for an hour after the last activity, then backs off
to 15 minutes. A 6-hour watch costs roughly a fifth of the API calls it used to,
while the first minute gets faster.


## dnbg-workflow 2026.8.6 — 2026-08-08

The reviewer bot's credentials move from `~/.config/agent-reviewer/` to
`~/.config/dnbg/reviewer/`, so everything this marketplace writes to disk now
lives under one `dnbg` directory. The override environment variable is renamed
`REVIEWER_CONFIG_DIR` → `DNBG_REVIEWER_CONFIG_DIR`.

The GitHub App itself is **not** renamed. It stays `agent-reviewer-<your-login>`,
because it is your identity on other people's pull requests rather than something
this marketplace owns.

## Migration
If you have already set up the reviewer bot, move its directory:

    mkdir -p ~/.config/dnbg && mv ~/.config/agent-reviewer ~/.config/dnbg/reviewer

Nothing reads the old location any more, and there is no compatibility fallback.
An unmigrated install fails with `reviewer bot is not set up (no credentials in
<dir>)` naming the directory it searched, so it says exactly what is wrong rather
than failing silently.

If you set `REVIEWER_CONFIG_DIR`, rename it to `DNBG_REVIEWER_CONFIG_DIR`.


## dnbg-practices 2026.8.1 — 2026-08-07

First release. `coding-practices` now ships as its own plugin, so it can be
installed on its own — no hooks, no `gh`, no forge assumptions, works anywhere.

Previously it was only available inside `dnbg-workflow`, which meant taking two
enforcement hooks and five GitHub-specific skills to get it.


## dnbg-workflow 2026.8.5 — 2026-08-07

`coding-practices` and `work-summary` have moved out into their own plugins,
`dnbg-practices` and `dnbg-work-summary`. This plugin now carries the GitHub
workflow: `git-workflow`, `issue-workflow`, `velocity-tradeoff`, `reviewer` and
`reviewer-setup`, plus the two enforcement hooks.

`prototype-velocity` is renamed `velocity-tradeoff`. The old name described a
project stage; the skill's own framing is that the trade is a ratio — blast
radius, reversibility, time-to-notice, test coverage, users — and not a fact about
the project.

## Migration
**Any repo whose `CLAUDE.md` opts in must change
`dnbg-workflow:prototype-velocity` to `dnbg-workflow:velocity-tradeoff`.** The old
name does not error; it silently stops loading, so the opt-in simply stops taking
effect.

If you want `coding-practices` or `work-summary`, install them:

    /plugin install dnbg-practices@dnbg
    /plugin install dnbg-work-summary@dnbg

or `/plugin install dnbg-all@dnbg` for everything. This plugin does **not**
depend on them.


## dnbg-work-summary 2026.8.1 — 2026-08-07

First release. `work-summary` now ships as its own plugin. It has no dependencies
on the other skills and installs no hooks.


## dnbg-all 2026.8.1 — 2026-08-07

First release. Installs `dnbg-practices`, `dnbg-workflow` and `dnbg-work-summary`
— everything in this marketplace, in one command.

Its dependencies are unversioned, so it tracks whatever version of each sibling
the marketplace provides rather than pinning them.


## dnbg-workflow 2026.8.4 — 2026-08-07

Only `github.com` remotes are covered by the enforcement hooks now. The owner
match previously ignored the remote's host, so listing a GitHub org also gated a
same-named org on GitLab or Bitbucket — blocking edits there while every skill
instructed the agent to run `gh` commands that cannot work against that remote.

Also fixes a remote with an explicit port (`ssh://git@github.com:22/owner/repo`)
parsing the port as the owner, which made a covered repo read as uncovered and
silently lose its gate.

## Migration
If you left `owners` empty because you work on a non-GitHub host, you no longer
need to — set it to the GitHub accounts you want enforced and non-GitHub remotes
are ignored regardless. GitHub Enterprise hosts are *not* covered; that is
deliberate, since the skills' `gh` usage has not been verified against them.


## dnbg-workflow 2026.8.3 — 2026-08-07

The plugin no longer updates itself. Its self-update hook is removed, so it now
makes no network access at all, and what you install is what runs until you
update it.

Claude Code's own per-marketplace auto-update does the same job and does it
sooner: it checks after each session starts rather than throttling to once every
four hours.

## Migration
Nothing breaks, but **you will stop receiving updates automatically** unless you
turn them on. In `/plugin` → Marketplaces → dnbg → Enable auto-update. The removed
hook also left a throttle stamp behind; delete it if you like:

    rm -f "${XDG_CACHE_HOME:-$HOME/.cache}/dnbg-workflow/last-update"


## dnbg-workflow 2026.8.2 — 2026-08-07

The PR watcher used by `git-workflow` is now the same hardened script `reviewer`
uses. The author side previously inlined its own loop, which polled for a review
on the current commit — right after pushing a fix, wrong after replying in
threads, where nothing moves and the watcher matched the review it had already
handled.

`git-workflow` also gains runnable commands for enumerating unresolved review
threads and for replying in a thread and resolving it, replacing prose that was
easy to skip.


## dnbg-workflow 2026.8.1 — 2026-08-07

Plugin versions move to `YYYY.M.N` — year, unpadded month, Nth release of that
plugin that month. Each plugin carries its own counter, and releases are driven by
changelog fragments rather than firing on every merge. Releases are now tagged
(`{plugin}--v{version}`) and published as GitHub Releases.

Nothing is required of you. The previous two-component scheme (`2026.4`) was not
semver-parseable, so no tag it produced could be selected by plugin dependency
resolution; anyone scripting against it should expect three components from now
on.
