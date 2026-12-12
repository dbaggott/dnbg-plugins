# Issue workflow: the design check

Part of the `issue-workflow` skill, and shared by every skill that writes,
reviews or builds a design: they cite this file for the check, for what makes a
design finding blocking, and for how a finding is answered.

## The question

> Is this design simple and principled, without the need for special edge cases?

A yes or no is not an answer. The answer is these parts, in order:

1. **The core rule**: what the design does, in a sentence or two. Needing the
   second one is itself something to justify.
2. **Every exception to it**: each place where the core rule, applied plainly,
   would give a different answer from the design's, whatever its shape: a
   condition or guard, and also a clause, list entry, cap or timeout,
   carve-out or added class. A limit on scope, which says which cases the rule
   covers at all, or a difference in format is not one. For each, say why the
   problem itself requires it, judged at the cause rather than the symptom, or
   name the model that would remove it.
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

## Answering a finding

For every finding, the first question is whether it points towards a way the
design can be improved.

Ask it before choosing how to answer the finding, and answer it at the cause:
"the parser didn't handle an empty list" restates the bug; it is not a cause.
When the model is the cause, change the model.

**Scope.** Every finding, whatever raised it: the branch's self-review (the
standards pass and the code-review tool), a PR review, a spec review, CI failing
on code the branch did not write, a bug issue, or the operator. And whatever its
answer: fixed, taken, or declined. A test or lint failure in what the branch
wrote, before or after the push, is not a finding, unless your fix for one such
break caused another: that is signal (b) in check 4, and the whole section
applies.

**Declining is answered too.** "The issue rules it out" does not end the
question. When a finding points at a better design than the agreed one, that is
a design change for the operator, per `references/resolving.md`, "Surface design
changes that emerge mid-implementation".

**The written answer is one line per finding:**

```
Design: <the improvement, and what was done with it>
Design: none — <why the cause is local>
```

It goes where that finding's answer is recorded: the reply to the finding when
it has one, as a review finding does; otherwise the body of the commit that
fixes it, one line per finding the commit fixes; or, for a finding declined
without a reply, the PR description, beside the decline and its reason. A `none`
names the cause; one that does not is no answer. Siblings a fix leaves are named
in its line.

**How to answer it.** These four checks find the answer; they are not written
out.

1. **What the answer adds.** Anything it adds to cover a case the core rule
   gets wrong is an exception, whatever its shape: answer part 2 of the
   question for it.
2. **The class, not the instance.** State the cause in general terms, then
   search for siblings that share it: other callers, inputs, parallel paths,
   or on a spec, other sections resting on the same assumption. A
   sibling found means a design problem even on a first report. The fix covers
   the cause, or names the siblings it leaves.
3. **The structural alternative.** Name the best fix that changes the model
   before choosing, and why the local fix wins if it does.
4. **The two signals.** Read the history of the lines you are changing (`git
   log -L` or blame, for earlier fix commits) and the earlier findings on this
   PR or issue; a spec has only the second, its earlier review rounds. When (a)
   earlier defects or design findings hit the same area, or (b) an earlier fix
   caused this finding, a local fix is presumed wrong: change the model, or say why the
   model is sound in the `Design:` line.
