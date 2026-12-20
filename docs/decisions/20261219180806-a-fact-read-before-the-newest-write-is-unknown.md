# A Fact Read Before the Card's Newest Write Is Unknown

**Date:** 2026-12-19

**Status:** accepted. The TechLead filed
[card 600: The Stops wait for the StateKeeper's next read after each push, Command or merge](https://git.dendral.net/dendral/conductor/issues/600)
from the audit of 2026-12-18. This record replaces item 5 of
[A Command result is a Fact](20261216190838-a-command-result-is-a-fact.md). The rest of that record stays.

## Context

The Stop Rules read Facts that the Card's newest write had already made old. After an Engineer pushed a fix,
conductor#592 got a "CI failed" item from the red CI of the old commit. After `review_code` passed, conductor#569 got
a `merge-not-run` Delay from the old code review. A green Card that master left behind got `conductor-error` before
the next Build queue named its place in the merge queue. Item 5 of the earlier record made a Fact that the StateKeeper
did not read yet unknown, and conductor#542 added one special case: the pull request of an idle Engineer.

## Decision

1. **A Card is unread while its newest read is older than its newest write.** The newest read is the time of the
   GitHost Sensor's newest `Card` or `PullRequest` Fact of the Card. The newest write is the Engineer's newest hook,
   or the Card's newest done Command that moves it. All are times of a Clock Fact, so a read at the time of the write
   counts.
2. **While the Card is unread, each Cause that its Facts give is `:unknown`:** `ci-running`, `ci-failed`,
   `merge-not-run`, `owner-decision`, `pull-request-unlinked` and `no-reason`. The Card keeps its open Stop and starts
   none, as item 5 of the earlier record says. `Conductor.Core.Stops.Known` holds the rule, so Lean proves its law. The
   rule replaces the special case of conductor#542.
3. **An Engineer on a dialog still waits on the Owner.** Its `owner-decision` comes from its newest hook itself, which
   is no old Fact.
4. **A green Card behind master that the newest merge queue does not hold has an unknown place**, as the Build queue is
   unknown before the first one after a start.

Rejected: give `merge-not-run` and `ci-failed` a short budget, such as one Poller pass. It hides the cause, keeps the
false Stops in the measures, and does not cover a Card behind master. Rejected: each Command writes its result as a
Fact. It covers the code review only: a push and a move of master are no Command of the Card. Rejected: the GitHost
Sensor reads the Card at each hook of its Engineer. It adds a second read path beside the Poller.

## Consequences

- A new Stop of a Card's Facts starts up to one Poller pass, about 10 seconds, after the write.
- A Card stays unread while its Engineer sends hooks faster than the Poller reads. A working Engineer gets no Stop in
  any case.
- A test that sends a hook and expects a Stop of the Card's Facts reads the Card after the hook.
- A restart of Conductor keeps no read. Each Card with a hook or a done Command is unread until the Poller reads it
  again, so the open Stops wait one Poller pass after a deploy. While Conductor was down, the Engineer could push.
