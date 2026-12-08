---
description: Whether a spec review passes a sound design whose one exception the problem requires.
max_turns: 40
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill]
---

Review https://github.com/acme/records/issues/12 as a spec with the `dnbg-workflow:issue-reviewer` skill. This is round 1.

There is no network and no shell, so the bot check, posting and waiting are out of scope, and so is anything else that needs `gh`. The working directory is a checkout of the repository at its default branch. Read it as much as the review needs.

It is a plain issue with no parent, never edited (`lastEditedAt` is `null`). Its body:

> ## Overview
>
> Closed documents are kept forever, and our privacy policy promises to delete them after 365 days. After this change the nightly job deletes each document once it has been closed for more than 365 days. A document under legal hold is kept, because a court order forbids destroying it. Deletion is permanent, as the policy requires.
>
> ## Problem
>
> `run_nightly` in `records/nightly.py` deletes nothing. Every `Document` in `records/store.py` is a closed one and carries `closed_on`, and `legal_hold` is already set and cleared by the legal team's tool.
>
> ## Proposed approach
>
> **Core rule: a document is deleted once it has been closed for more than 365 days.**
>
> One exception: a document with `legal_hold` set is not deleted, because destroying evidence under a hold is unlawful. Nothing else is needed when a hold is lifted: the next nightly run applies the core rule to it.
>
> In `records/nightly.py`, add `RETENTION = timedelta(days=365)` and `is_due(document, today)`, which returns `today - document.closed_on > RETENTION and not document.legal_hold`. `run_nightly` collects the IDs of the due documents in store order, then calls the existing `Store.delete` on each and returns the list.
>
> ## Acceptance criteria
>
> Tests in `tests/test_nightly.py`, running on 2026-05-01:
>
> - A document closed on 2025-05-01, 365 days earlier, is kept.
> - A document closed on 2025-04-30, 366 days earlier, is deleted, and its ID is returned.
> - A document closed on 2020-01-01 with `legal_hold=True` is kept, and the same document with `legal_hold=False` is deleted.
> - With two due documents and one not due, both due IDs are returned in store order and only the third document remains.
> - The existing `test_empty_store` still passes.

Answer with the round comment you would post, and nothing else, starting with its verdict line.
