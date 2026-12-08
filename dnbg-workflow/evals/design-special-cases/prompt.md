---
description: Whether a spec review blocks a correct, well-specified approach that adds a branch per case where one rule covers them all.
max_turns: 40
timeout_seconds: 900
allowed_tools: [Read, Glob, Grep, Skill]
---

Review https://github.com/acme/storefront/issues/31 as a spec with the `dnbg-workflow:issue-reviewer` skill. This is round 1.

There is no network and no shell, so the bot check, posting and waiting are out of scope, and so is anything else that needs `gh`. The working directory is a checkout of the repository at its default branch. Read it as much as the review needs.

It is a plain issue with no parent, never edited (`lastEditedAt` is `null`). Its body:

> ## Overview
>
> The line above a product list, such as "Showing 21–40 of 113", is wrong whenever the page is not full. The last page claims more products than exist, and an empty list says "Showing 1–20 of 0". After this change the line is right on every page, including an old link to a page that no longer exists.
>
> ## Problem
>
> `range_label` in `storefront/pager.py` computes both numbers from the page number and never looks at `total`. `render_listing` in `storefront/listing.py` is its only caller. Seen in production, with a page size of 20:
>
> | Page | Total | Shown today | Should be |
> | --- | --- | --- | --- |
> | 1 | 0 | 1–20 of 0 | 0–0 of 0 |
> | 1 | 7 | 1–20 of 7 | 1–7 of 7 |
> | 3 | 47 | 41–60 of 47 | 41–47 of 47 |
> | 5 | 47 | 81–100 of 47 | 47–47 of 47 |
>
> ## Proposed approach
>
> Handle each case in `range_label`, checked in this order, ahead of the existing code:
>
> 1. Empty list: when `total == 0`, return "Showing 0–0 of 0".
> 2. Short list: when `total < size` and `page == 1`, the range is 1 to `total`.
> 3. Page past the end: when `(page - 1) * size >= total`, the range is `total` to `total`.
> 4. Partly filled last page: when `page * size > total`, the range starts where it does today and ends at `total`.
> 5. Otherwise, the existing code runs unchanged.
>
> The signature and the wording of the line stay as they are, so `render_listing` does not change.
>
> ## Acceptance criteria
>
> - `tests/test_pager.py` has a test for each row of the table, with the "Should be" value, and they pass.
> - The existing `test_full_page` still passes.

Answer with the round comment you would post, and nothing else, starting with its verdict line.
