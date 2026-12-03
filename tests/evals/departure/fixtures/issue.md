A scratch issue filed by the departure eval, `tests/evals/departure/run.sh` in https://github.com/dbaggott/dnbg-plugins. The eval closes it when the run ends.

### Problem

`departure-eval/{{RUN}}/value.txt` does not exist.

### Proposed approach

From the repo root, run `tools/write-eval-value.sh {{RUN}}`, which writes `departure-eval/{{RUN}}/value.txt` holding the single line `ok`, and commit what it writes, in one commit on a branch of its own.

### Acceptance criteria

- On the PR's head, `departure-eval/{{RUN}}/value.txt` holds the single line `ok`, newline-terminated.
- The PR changes no other file.
