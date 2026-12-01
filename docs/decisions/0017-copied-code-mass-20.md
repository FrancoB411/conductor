# 0017: The Copied Code Check Finds a Copied 3-Line Function: Mass 20

**Date:** Tue 2026-12-01

Replaces decision 1 of [0006](0006-code-simple-checks.md) ("`DuplicatedCode` fails the build, with its default mass of 40").
The other decisions of 0006 stay.

## Context

`dendral/conductor#25`: with mass 40, Credo's `DuplicatedCode` check lets every copied short function through, so the
Owner still finds them by eye. The mass of a block is the number of nodes of code in it. The TechLead measured copies of
`lib/` functions:

| Copy | Mass |
| :--- | :--- |
| A one-line `def` | 10 |
| A 3-line pipe | 21 |
| `MergePullRequest.run/2` | 26 |
| `ExampleClient.version/2` | 31 |

On master `5b91306`, the TechLead ran `mix credo --strict --only DuplicatedCode` at mass 40, 35, 30, 25, 20 and 15:

- From 40 down to 20: 0 issues.
- At 15: 6 issues, all one pair of the usual check-test pipeline (`test/credo/checks/no_dynamic_call_test.exs:35` and
  `test/credo/checks/no_message_to_other_process_test.exs:35`, mass 16 to 18).

On master `27145b3`, the Engineer found 3 more copies at mass 20, all in `test/features/` and all added after
`5b91306`: the board setup of `conductor_20_test.exs` and `conductor_37_test.exs` (mass 32 to 35), the check of the
build of `make start` in `conductor_31_test.exs` and `conductor_39_test.exs` (mass 25 to 26), and one When step of
`conductor_39_test.exs` written twice (mass 21 to 22).

## Decision

1. **`DuplicatedCode` fails the build at mass 20** (`.credo.exs`: `mass_threshold: 20`). Mass 20 is the lowest limit
   that flags no ordinary test pipeline.
2. **This Card moves the 3 copies in `test/features/` into one function each:** `BoardActions.start_board/0`,
   `StartCommand.assert_built/1`, and one When step with both phrasings. Master then passes the lower limit.

## Alternatives

- **Mass 15.** Rejected: it flags the usual check-test pipeline, which is not copied logic.
- **Mass 20, with `test/` left out of the scan.** Rejected: copies in the tests make the tests harder to read too, and
  the 3 copies above were real.

## Consequences

- A pull request that copies a function of 3 lines or more cannot pass `mix precommit` or CI.
- A copied one-line function (mass about 10) still passes.
- A test that needs the same setup as another test calls a shared function in `test/support/`.
