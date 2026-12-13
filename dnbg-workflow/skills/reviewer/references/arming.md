# Reviewer: arming the PR watch

Part of the `reviewer` skill. Read this before your first arm of a session, from
`SKILL.md`'s "Watch the PR (in-session)". `<skill-dir>` is the skill's Base
directory.

1. **Record state** after each action: the HEAD SHA you last reviewed, a
   timestamp marking "handled up to here" (on the first arm, the review's
   `submitted_at`, per the first-arm rule in
   `watch-issue.sh`'s header; a re-arm runs the printed `── re-arm ──` line, which carries it, per
   `references/watch.md`), and the SHA of the verdict you last handled — nothing
   yet, on a first arm.

   ⚠️ **`<last_head>` is the full 40-character SHA** — take it from
   `gh pr view <n> --repo <repo> --json headRefOid --jq .headRefOid`, never an
   abbreviated one you happened to print for a human. The watcher compares it as a
   string against what GitHub returns, so a short SHA can never match; it is
   refused (`result=ERROR reason=bad-args`). `<last_verdict_sha>` is compared
   against `commit.oid` the same way and is refused the same way.
2. **Start `watch-pr.sh` as a watch**: on a first arm after a review by
   running the line `post-review.sh` printed under `── arm ──`, and on a re-arm
   its printed `── re-arm ──` line. It blocks until something happens, so its idle polling never
   enters the conversation; the harness wakes you when it returns:

   ```bash
   # --last-verdict makes the verdict check level-triggered rather than counted
   # against <since_iso>, so another reviewer's verdict that landed while no watch
   # was running still wakes you. Your own verdicts never do — the same slug filter
   # that keeps you from waking on your own comments applies here. Empty means "I
   # have handled no verdict yet"; on a re-arm pass the SHA of the one you last
   # handled, or the watch wakes on it again on its first tick, every time.
   "<skill-dir>/../../scripts/watch-pr.sh" <owner>/<repo> <n> <last_head> <since_iso> \
     <slug> \
     --role=reviewer [--was-draft] [--last-verdict=<sha>] \
     [--last-checks=<names>] [--last-checks-head=<sha>] \
     --round-dir=<draft directory>
   ```

   `--round-dir` is where the watch writes the round it fetches on a wake: your
   draft directory (`<skill-dir>/../git-workflow/references/draft-files.md`),
   which the re-arm line keeps.

   `--role=reviewer` is what makes this the reviewer's watch: the author's pushes
   are the wake rather than noise, merge state is not your business, `IDLE` is
   routine, and the window is the long one. The slug is your bot's and must be
   passed — only the author role can derive its own.

   **Re-arm from the `── re-arm ──` line the watch prints**, not from values you
   reconstruct. It carries `since` set to that run's own `now`, which is the only
   value that leaves no gap; a clock reading taken when you re-arm skips whatever
   landed in between, and activity is counted against `since`, so it is lost
   rather than deferred.

   It reads with your own `gh` auth (so it doesn't expire mid-watch), tolerates
   transient `gh` failures, and excludes the bot's own activity under *both*
   login forms (`<slug>` from GraphQL, `<slug>[bot]` from REST), so you never wake
   to react to your own posts. `IDLE` is normal for a quiet PR — just re-arm.

   `--was-draft` is for waiting on a draft to be marked ready, per
   `references/draft-pr.md`.
