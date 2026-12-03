# Reviewer: when a write as the bot fails

Part of the `reviewer` skill. `SKILL.md`'s "Post as the bot" sends you here when
the role resolver refuses (`as-role.sh: result=ERROR reason=<reason>`, exit
125, or a `result=ERROR` line from `--login`), when a call that should work
answers `Resource not accessible by integration`, and when the review POST
returns a 5xx.

## Refusals

The resolver never runs the command as anyone but the bot. When it cannot, it
exits 125 without running it, after a stderr line
`as-role.sh: result=ERROR reason=<reason>` and what to do. The `--login` call
prints the same `result=ERROR reason=<reason>` on stdout instead, still exiting
0, so read the line rather than the status.

- **`not-configured`** — the bot isn't set up: **stop and run the
  `reviewer-setup` skill** (one-time App creation). Don't post under your own
  account instead; the reviewer has no fallback, by design.
- **`credential`** — the mint failed, and its message says why. If it says the
  App isn't installed on `<owner>`, install it there (also `reviewer-setup`).
- **`shared-identity`** — two roles are configured with one App, which the
  message names, and each role needs its own. Stop and give one of the two its
  own App with `reviewer-setup` for that role alone, its bootstrap run as
  `--roles <role>`; run without `--roles`, it skips both as already set up.
  Where the two share a `DNBG_<ROLE>_CONFIG_DIR` or a `DNBG_<ROLE>_APP_ID`,
  separate that first: a bootstrap into a shared directory overwrites the other
  role's credentials.
- **`no-login`** — only the `--login` call gives it: the App is configured but
  its login is unknown. Stop and set the App's slug beside the role's other
  settings: `slug` in the `config.json` its credentials are in, or
  `DNBG_REVIEWER_SLUG` beside the `DNBG_REVIEWER_*` variables that configure it.

Any other reason is an argument or operator error: stop and report its message.

## `Resource not accessible by integration`

On a call that *should* work, the App predates the current permission set: an
App is built from the manifest at creation, so one set up earlier never gains a
permission added since. See **Repair / rotate** in `reviewer-setup` —
re-running the bootstrap does not fix it.

## A 5xx on the review POST

**Re-list the reviews before retrying — the write may have succeeded.** An
observed `502` had already posted; a blind retry adds a second blocking review
to the PR.

```bash
gh api repos/<repo>/pulls/<n>/reviews \
  --jq '.[] | {id, state, commit_id, user: .user.login, submitted_at}'
```

Your POST landed if a review from the bot sits at `<head-sha>` with the state you
sent — then don't re-post. List unfiltered: a filter narrowed to the SHA or the
login answers empty both when nothing posted and when the filter was wrong.
