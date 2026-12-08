# Issue workflow: the design check

Part of the `issue-workflow` skill, and shared by every skill that writes,
reviews or builds a design: they cite this file for the check, for what makes a
design finding blocking, and for how one is fixed.

## The question

> Is this design simple and principled, without the need for special edge cases?

A yes or no is not an answer. The answer is these parts, in order:

1. **The core rule**: what the design does, in a sentence or two. Needing the
   second one is itself something to justify.
2. **Every exception to it**: each place where the core rule, applied plainly,
   would give a different answer from the design's. A limit on scope or a
   difference in format is not one. For each, say why the problem itself
   requires it, or name the model that would remove it.
3. **Ownership**: who owns each decision and each fact. Each has one owner, and
   it is the right one.
4. **Reuse**: what the app already has for this, and whether the design extends
   it or adds a second way.
5. **Fit**: whether the app's structure ends up better or worse, and whether
   the design builds on something that should be fixed first.
6. **Comparison**: the design you would make from the problem and the code, and
   whether it is simpler, safer or cheaper to run than this one.

Read the code around the change that ownership, reuse and fit turn on, not only
the lines the issue or the diff names: an existing owner is usually in a file
neither mentions. Search for what already decides or stores the same thing. A PR
reviewer reads that code at the head SHA, within the limits on whole-file reads
in `reviewer`'s "How to do the work", step 2.

Judge by the coding standards the always-on "Coding standards stack" rule has
you load, where there are any. The check stands without them.

## What makes a design finding blocking

It names both:

- **the cost**: a structural one, such as the next case that will need another
  branch or the fact that two places now decide, or what it risks or spends that
  the better design does not;
- **a concrete better design.**

Without both, it is an observation. "The author justified it" does not remove
the cost: a reason counts when the problem requires the exception, not when the
chosen model does.

An objection the operator has already decided is settled: raise it again only as
an observation. The issue's body or its decision log records the decision, or
the PR description when there is no issue.

Structure that was already poor is blocking when the change makes it worse or
works around it. Otherwise it is an observation naming a possible follow-up.

In a PR review, blocking is Fix before merge, and an observation about existing
structure is Not this PR.

**Findings with one cause are one finding, about the cause.**

## Fixing a finding

On a spec or a PR, before adding a condition, ask why the design did not already
cover the case. When the model is the cause, change the model.
