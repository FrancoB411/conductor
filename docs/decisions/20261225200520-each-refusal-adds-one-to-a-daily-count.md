# Each Refusal Adds One to a Daily Count

**Date:** Fri 2026-12-25

**Status:** accepted. The TechLead named the options and the pick in
[card 761: Conductor counts each refusal of its tool policy and its reply rules by rule and day, instead of refusing with no record](https://git.dendral.net/dendral/conductor/issues/761),
and the Owner moved the Card into Build. The Engineer chose when Conductor saves the counts.

## Context

The security review of 2026-12-25 names rules to drop and rules to change. For almost every rule it found no count of
its refusals. So nobody could tell a rule that stops real mistakes from a rule that only costs turns.

## Decision

1. Conductor keeps one count for each day, hook, rule and Role in the table `refusals`, for 56 days. The table holds no
   command and no text.
2. The hook is a part of the key. A secret form refuses a reply, but it only warns about a tool output. The two cost the
   session a different amount, so they get their own counts.
3. The StateKeeper adds each refusal to a count in memory, and saves the counts at the next Clock Fact. So no hook waits
   for a write, and a failed write loses no count.

Rejected alternatives:

- **One row for each refusal, with its command.** A command can hold a secret, and the scan of a tool output can fire
  at nearly every tool call.
- **A line in the server log.** The log rotates, and a week of counts goes with it.
- **A write at each refusal.** The PostToolUse hook records its session state in the StateKeeper before it answers. So
  it would wait for the write.

## Consequences

- The Owner decides on numbers which rules to keep. The TechLead reads them with the query `refusals`.
- A crash or a restart of the StateKeeper loses the refusals since the last Clock Fact, about 1 second.
- A rule that refused nothing has no line.
