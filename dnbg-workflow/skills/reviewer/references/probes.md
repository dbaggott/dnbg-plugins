# Reviewer: probes and generated artifacts

Part of the `reviewer` skill. `SKILL.md`'s step 4 sends you here before you run
a probe of a doubted claim, and when a PR touches an artifact a committed
pipeline generates.

## A probe of one doubted claim

**Instrumented reproduction of one doubted claim is the exception to "read the
check results", and it's your sharpest tool.** Reach for a probe when a claim
is load-bearing and you don't believe it — a comment asserting a guard closes a
hazard, a race the code claims to handle.

**The trigger is doubt about a specific claim, not a failing check.** The
most valuable probes are routinely run while CI is green; a rule keyed on red
CI talks you out of exactly those. Don't read check state to decide.

Say what the probe must **exercise**, then confirm the run reached that path
**under the conditions the target actually runs in** — the shell its shebang
names, its real working directory, its real input set. A probe that never
drives the path reads as confirmation; one that drives it under a mismatched
harness invents a finding. All three mismatches have fired: `zsh`'s `echo`
expands escapes a `#!/usr/bin/env bash` script never sees, a file copied to a
scratch directory can't source its siblings, a linter aimed at one file
reports what CI's whole-directory run doesn't. A mismatched harness is grounds
to re-probe, never to report. Put the answer in the assertion message; runners
swallow stdout.

A probe that executes something runs in a worktree, per
`references/worktree.md`.

## A generated artifact

**A generated artifact is render-verified once, not every round.** For anything
a committed pipeline derives — a `.gif` from a `.cast` from a script, a
snapshot, a lockfile, a fixture — review the *generator*, confirm the artifact
was regenerated (the blob changed), and render it at the first review that
touches it. Rendering proves what no text diff can: what a reader sees. Later
rounds re-prove it at the same cost, so re-render only when the pipeline
itself changes.
