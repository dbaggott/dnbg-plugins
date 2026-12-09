# Issue workflow: the design check

Part of the `issue-workflow` skill, and shared by every skill that writes,
reviews or builds a design: they cite this file for the check, for what makes a
design finding blocking, and for how a bug or a finding is fixed.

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

## Fixing a bug

Before adding a condition, ask why the design did not already cover the case.
When the model is the cause, change the model.

**Scope.** A bug here is either of:

- a defect in behaviour that existed before your branch, whatever reported it:
  a bug issue, the operator, CI failing on code the branch did not write;
- a review finding on a spec or on pushed work, new code included.

Breakage in the branch's own unfinished code (a test failing mid-implementation, a lint error,
the branch's own pre-push code review) takes only the sentence above, unless
your fix for one such break caused another: that is signal (b) in check 4, and
the whole section applies.

Before writing the fix, answer these, and write the answer where the fix is
recorded: the commit body, or the reply to the finding. On a spec, the reply.

1. **What the fix adds.** A condition, guard, special case, retry or fallback is
   an exception to the design's core rule: answer part 2 of the question for it,
   why the problem itself requires it or the model that removes it.
2. **The class, not the instance.** State the cause in general terms, then
   search for siblings that share it: other callers, inputs, parallel paths,
   or on a spec, other sections resting on the same assumption. A
   sibling found means a design problem even on a first report. The fix covers
   the cause, or names the siblings it leaves.
3. **The structural alternative.** Name the best fix that changes the model
   before choosing, and why the local fix wins if it does. When it does, that
   is one sentence.
4. **The two signals.** Read the history of the lines you are changing (`git
   log -L` or blame, for earlier fix commits) and the earlier findings on this
   PR or issue; a spec has only the second, its earlier review rounds. When (a) earlier bugs hit the same area, or (b) an earlier fix
   caused this bug, a local fix is presumed wrong: change the model, or say in
   writing why the model is sound.
