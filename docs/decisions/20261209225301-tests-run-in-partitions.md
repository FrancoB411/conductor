# The Test Suite Runs in Partitions, One SQLite File Each

**Status:** accepted. The TechLead chose test partitions in the design review of
[card 407: CI and mix precommit run the test suite in parallel partitions, each with its own SQLite database, so every Card waits less for its tests](https://git.dendral.net/dendral/conductor/issues/407).

## Context

218 of 395 test files run one at a time, because the StateKeeper, the test GitHost and the test Engineer are named
processes of the one test BEAM. Each Card waits on CI, so a slow suite slows every Card.

The first design gave each test its own StateKeeper, so that more test files could run async. The test database is
SQLite, which takes one writer at a time, and a sandbox test holds its write transaction until it ends. Async tests
that write would wait on each other, or fail with busy errors.

## Decision

1. **`mix test.partitions` runs the suite as N `mix test --partitions N` at the same time**, one BEAM each. Each
   partition has its own `MIX_TEST_PARTITION`, so it writes its own SQLite file (`config/test.exs`) and starts its
   own named processes. No test changes.
2. **With `--cover`, each partition exports its coverage, and the task merges it** into the one
   `cover/cobertura.xml` that the changed-line check of CI reads. On the same commit, the merged report and the report
   of one BEAM gave the same covered state on each of the 5581 lines.
3. **One more run, the whole-suite check, runs at the same time.** It loads every test file in one BEAM and runs only
   `test/features/every_feature_runs_test.exs`, the one test that needs every test module loaded. In a partition, that
   test gives no verdict.
4. **CI and `mix precommit` run the same 4 partitions, from one setting** (`Conductor.TestPartitions.count/0`). The
   workstation runs CI and up to 6 Engineers at once. Two tests that wait a fixed short time failed at 14 partitions
   on a full machine, and passed at 4; a flaky `mix precommit` costs more than the 30 s that 14 partitions save. With
   coverage, 4 partitions ran as fast as 14, with half the memory. Rejected: one partition for each core in
   `mix precommit`. `mix precommit` can add `--cover` with no other change (card 415). Each partition runs its part of
   ExUnit's async cases (`--max-cases`).

Rejected: a StateKeeper for each test with async test files, for the SQLite reason above. Card 410 holds the async
tests inside a partition, for the Owner to decide after these numbers.

## Consequences

The spike ran on the 14-core workstation that is also the CI server, while CI jobs of other Cards ran beside it
(about 8 GB of their BEAMs). Wall time of the whole task; memory is the peak of this run's BEAMs.

| Run | Wall time | Memory |
|---|---|---|
| `mix test`, one BEAM | 195 s (267 s in an earlier run) | 1.2 GB |
| `mix coveralls.cobertura`, one BEAM (CI before) | 200 s (153 s) | 1.1 GB |
| 2 partitions, `--cover` | 147 s | 1.9 GB |
| 4 partitions, `--cover` (CI) | 93 s (91 s, 3 partitions: 88 s) | 2.4 GB |
| 14 partitions, `--cover` | 98 s (90 s) | 5.0 GB |
| 4 partitions (`mix precommit`) | 87 s (85 s) | 2.3 GB |
| 14 partitions | 57 s (66 s, 51 s, 59 s) | 4.6 GB |

- The slowest partition sets the wall time: it holds the most sync tests, and each partition needs 15 to 25 s to
  start. More partitions than 4 gain little with coverage, because each BEAM cover-compiles the app.
- Two tests failed only at 14 partitions, on a full machine: the timeout test of
  `test/conductor/adapters/reviewer/claude_code_test.exs` and the late-exit test of
  `test/conductor/runtime/deploy/rollback_test.exs`. Each waits a fixed short time; neither shares a file, a port or a
  name with another partition. At 4 partitions they passed.
- `mix test` still runs the suite in one BEAM, so a run of one file stays as it was.
