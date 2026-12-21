# An Owner Step Is a Generic Log Line

**Status:** accepted. The TechLead filed
[card 674: A red required check whose log names an Owner step stops the Card for the Owner](https://git.dendral.net/dendral/conductor/issues/674)
after an Engineer got two Fresh Starts for a red job that only the Owner could clear.

## Context

Some CI jobs fail until the Owner does a step, such as a write review whose PASS marker only the Owner posts.
Conductor told the Engineer of each red commit, and gave it a Fresh Start from the second red commit. The Engineer
cannot clear such a job. So it spent rounds, and it tried to work around the Owner's gate. Conductor needs a way to
tell a failure that only the Owner can clear from a failure that the Engineer must fix.

## Decision

A CI job that waits on the Owner prints one line that starts with `OWNER STEP:` and names the step. The GitHost
Sensor reads the log of each failed job once for each red commit, and keeps the line of each job in the `PullRequest`
Fact. When every failed job names an Owner step, the Card gets an `owner-decision` Stop whose text names each step,
and the CommandPicker picks no `tell_engineer` and no `fresh_start` for the commit.

- Rejected: a list of check names in Conductor's config that only the Owner clears. The same job also fails for
  faults that the Engineer must fix, so a name alone cannot tell the two apart.
- Rejected: Conductor reads the pull request comments for the PASS marker. Conductor then holds a rule of one repo.

## Consequences

- Any repo marks an Owner step the same way, and Conductor holds no rule of any repo.
- A repo whose job does not print the line gets no change: the Engineer hears of the red CI as before.
- The Sensor makes one log read for each failed job and red commit. A restart of Conductor reads the logs again.
