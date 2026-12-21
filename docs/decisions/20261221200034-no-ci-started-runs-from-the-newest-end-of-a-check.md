# "No CI Started" Runs From the Newest End of a Check

**Status:** accepted. The TechLead filed
[card 673: Conductor names a required check "No CI started" only when no other required check of the commit still runs](https://git.dendral.net/dendral/conductor/issues/673)
on the Owner's choice to fix the small bugs before v0.2.0. This record changes point 1 of
[Each wait runs from a saved time](20261219174516-each-wait-runs-from-a-saved-time.md): the wait still runs from a
time that Gitea saved, but not always from the push.

## Context

On 2026-12-21 the TechLead's to-do list twice said "No CI started on commit" while the PR QA run was in progress.
Its `e2e` job waited behind the other jobs of the run. Gitea gives a job no status while it waits in its run, so
`e2e` counted as a required check with no status. Conductor timed that check from the push, so it passed the
10-minute wait while CI still worked. The TechLead got an item that did not need the TechLead.

## Decision

1. **No required check of the commit is "No CI started" while one of them runs.** A required check whose status is
   `pending` runs. The `RequiredChecks` Fact names those checks as `running`.
2. **The wait runs from the later of the push and the newest end of a required check.** The `RequiredChecks` Fact
   holds that end as `ended_at`. So a job that starts only after the other jobs end gets its full wait.
3. **The GitHost Sensor takes both from the statuses that it reads already.** The Gitea Adapter reads the state and
   the update time of each status of the commit. No new call reaches Gitea.
   - Rejected: read the Gitea Actions runs of the commit, and wait while a run is in progress. That read is one more
     Gitea call for each open pull request at each read, and the Actions API is specific to Gitea.

## Consequences

- A job that waits its turn in a running run gives no "No CI started" item.
- A run that stops with a job that never starts still gives the item, one wait after the newest end of a check.
- A check that stays `pending` forever, such as a lost runner, gives no "No CI started" item. The `ci-running` Stop
  then becomes a Delay at the end of its budget, and the TechLead hears of it.
- The law "a Stop says No CI started only when no required check runs, a wait after the newest end"
  (`test/laws/stops_laws_test.exs`) keeps the rule.
