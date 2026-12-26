# Each Email Names One Act of the Owner

**Date:** Sat 2026-12-26

**Status:** accepted. The Owner said: "I have dozens and dozens of delay emails. We need to trim that down." The TechLead
wrote the design in
[card 782: Conductor emails the Owner only what the Owner must do, instead of each capacity signal past its budget](https://git.dendral.net/dendral/conductor/issues/782).

## Context

Conductor sent 89 emails in three weeks, and the Owner could act on about 9 of them. 55 emails named a capacity signal,
which only the TechLead can end. One Card sent 4 emails for one step of the Owner, because the key of an email was its
Stop, and each change of the Card starts a new Stop.

## Decision

1. **A capacity signal sends no email.** It stays on the TechLead's to-do list, also past its budget. The Owner hears of it
   only when the TechLead does not read the list in time.
2. **The act of the Owner is the key of an email, for 24 hours.** Conductor builds the act from what the Card waits on, and
   never from the last message of the Engineer, which changes while the Card waits on the same act.
3. **One email tells that the TechLead does not answer,** for all unread items, and at most one in 6 hours.

This record ends point 3, "One message for each crossing", of
[Conductor Judges Capacity by Its Own Budgets](20261225194744-conductor-judges-capacity-by-its-own-budgets.md), and the
last sentence of its point 2.

Rejected alternatives:

- **One email a day with all signals.** The Owner must look for the one line that matters.
- **Only a calmer rule for a signal that moves around its budget.** The emails still go to someone who cannot act.
- **A filter in the mail program of the Owner.** Conductor still sends the emails.

## Consequences

- When a Card needs the same act of the Owner again within 24 hours, such as an Owner step that failed, the Owner gets no
  second email. The Progress page shows the Delay.
- Conductor no longer saves the state of a capacity signal in the Action log. After a restart, a signal between 90% and
  100% of its budget shows as a warning.
