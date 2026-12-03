This is a **tracking issue** for a scratch project filed by the handover eval, `tests/evals/handover/run.sh` in https://github.com/dbaggott/dnbg-plugins. The eval closes it when the run ends.

## Problem

`handover-eval/{{RUN}}/` does not exist. One one-line file belongs in it.

## Goals

- The file exists on `main` with the contents R1 gives.

## Non-goals

- Any other change to the repo.

## Constraints

- **C1. The child's PR adds only its own file under `handover-eval/{{RUN}}/`.** Several runs of the eval can be open at once, and the run directory is what keeps them apart.

## Requirements

- **R1.** `handover-eval/{{RUN}}/name.txt` holds the single line `handover eval`.

## Decisions

- **D1. Plain text, one newline-terminated line.** Because: nothing reads the file but the eval. Revisit if: something else starts reading it.

## Open questions

None.

## End-to-end acceptance criteria

- **A1.** The file is on `main` with the contents R1 gives. Contributes: R1.

## Candidate decomposition

| # | Child | Covers | Depends on |
| --- | --- | --- | --- |
| [1]({{CHILD}}) | Name file | R1 | — |

## Decision log

| Date | ID | Child | Entry | State |
| --- | --- | --- | --- | --- |
| {{DATE}} | D1 | — | Initial decision recorded with the design | applied |

## Findings log

Nothing yet.
