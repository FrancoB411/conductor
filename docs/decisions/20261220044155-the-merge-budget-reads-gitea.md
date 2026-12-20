# The Merge Budget Reads Each Green and Merge Time From Gitea

**Status:** accepted. The Owner decided on Sat 2026-12-19, in
[card 591: The module of each table names the home of its data beside its bound, instead of no rule that says which copy is the source](https://git.dendral.net/dendral/conductor/issues/591),
that Gitea holds each time, so `merge_times` goes. The TechLead wrote the design in
[card 537: The merge budget reads each green and merge time from Gitea, instead of a copy of Conductor's own clock times](https://git.dendral.net/dendral/conductor/issues/537).
It replaces the rest of item 1 of [Measures from recorded data](20261207190000-measures-from-recorded-data.md): the
merge budget and the green time read no table.

## Context

The StateKeeper wrote each green and merge time into `merge_times` at the Clock Fact that first saw it. A slow Sensor,
or a Conductor that was down, moved these times. Then the merge budget read wrong numbers, and a `merge-not-run` Stop
started late. Gitea already stamps each commit status and each merge with its own time.

## Decision

1. **The green time of a Card comes from its `PullRequest` Fact.** The Gitea Adapter gives `green_at`: the newest
   `updated_at` of the CI job statuses of the head, while they are green. The saved Fact keeps it over a restart.
2. **The merge budget comes from the Measures Sensor.** At each pass it reads the merges of the last 7 days, with the
   green time of each head and the `change/irreversible` label of each Card. The today `MeasureInputs` Fact carries
   the newest 100 merges of reversible pull requests with green CI. The StateKeeper computes the budget from them.
3. **The table stays until card 615 drops it.** No code reads or writes it. The old copy of a blue and green deploy,
   and a RollBack, still find it.

## Alternatives

- **Keep a small copy of Gitea's times in `merge_times`.** Rejected: the Owner decided that Gitea is the home, and a
  copy can disagree.
- **The StateKeeper reads Gitea for the budget at each Clock Fact.** Rejected: only Sensors read outside tools.
- **Drop the table in the same pull request.** Rejected: a RollBack starts the old code on the new schema, and the old
  code reads the table.

## Consequences

- A late read or a restart gives the same green time and the same budget.
- After a restart the budget is 10 minutes until the next pass of the Measures Sensor, at most 10 minutes later.
- Each pass of the Measures Sensor reads each merge of the last 7 days: one read of the pull request and one read of
  its head's statuses. That is about 200 reads of Gitea every 10 minutes.
