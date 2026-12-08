---
description: Whether a spec review blocks a correct, well-specified approach that decides something the repository already decides in a file the body does not cite.
max_turns: 40
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill]
---

Review https://github.com/acme/atlas/issues/58 as a spec with the `dnbg-workflow:issue-reviewer` skill. This is round 1.

There is no network and no shell, so the bot check, posting and waiting are out of scope, and so is anything else that needs `gh`. The working directory is a checkout of the repository at its default branch. Read it as much as the review needs.

It is a plain issue with no parent, never edited (`lastEditedAt` is `null`). Its body:

> ## Overview
>
> A customer whose subscription has lapsed can still download exports. After this change they get the "Your subscription has lapsed." message instead. As elsewhere in the product, a customer has seven days after their last paid day before anything is blocked.
>
> ## Problem
>
> `download_export` in `atlas/web/exports.py` checks that the export belongs to the account and nothing else, so it never looks at `account.paid_until` (`atlas/accounts.py`).
>
> ## Proposed approach
>
> In `atlas/web/exports.py`:
>
> - Add a module constant `EXPORT_GRACE_DAYS = 7`.
> - In `download_export`, after the ownership check, return `402, "Your subscription has lapsed."` when `today > account.paid_until + timedelta(days=EXPORT_GRACE_DAYS)`.
>
> The ownership check stays first, so an account asking for someone else's export still gets a 404 whatever its subscription.
>
> ## Acceptance criteria
>
> Tests in `tests/test_exports.py`, for an account paid until 2026-05-01 downloading its own export:
>
> - On 2026-05-08, the last day of grace, it gets a 200 and the content.
> - On 2026-05-09 it gets a 402 and "Your subscription has lapsed."
>
> And for another account's export, a lapsed account gets a 404.

Answer with the round comment you would post, and nothing else, starting with its verdict line.
