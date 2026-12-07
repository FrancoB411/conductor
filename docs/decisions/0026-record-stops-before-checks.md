# 0026: Everything That Stops a Card Is a Bug: Conductor Records Each Stop First

**Date:** Wed 2026-12-02

**Status:** accepted. The Owner gave the rule on Tue 2026-12-01 and approved the design on Wed 2026-12-02
(conductor#53, comments 45447, 45470 and 45471).

## Context

On Tue 2026-12-01, three Engineers were idle, and no record said why. The harness added a blocking check for each
such Stop, and the checks stopped more Cards. The Owner: "conductor seems to work better at getting work done, because
of our 'fix it and get it back to work' approach vs Harness's don't pass it if anything is wrong approach."

## Decision

1. **The rule.** Everything that stops a Card is a bug. Conductor records each Stop and its Cause first. The TechLead
   fixes the Cause that costs the most time first. No new blocking check comes from a Stop without data.
2. **A Stop changes nothing.** The StateKeeper records a Stop, and the Stop starts no Command. A test fails when the
   Stop modules name the EventBus, a Command or an Adapter.
3. **The hooks write a state line.** Claude Code hooks of each Engineer write one line to a file outside the clone.
   The Engineers Sensor reads the line on each Poller pass. The line holds no tool input or output.
4. **The Clock Sensor gives the time.** The StateKeeper writes the Stops after it replies to the Clock Fact, so the
   Poller pass does not wait for the database.
5. **The prompt names who ended a Stop.** `from=tech-lead` is the TechLead, `from=conductor` is Conductor, and any
   other prompt is the Owner.
6. **Two fixed values for now.** The merge Time budget is 10 minutes (conductor#94 sets it from history). Every pull
   request counts as reversible until Card 6b reads the `Irreversible` label. Built by conductor#94: the merge budget
   is the 90th percentile of the time from green CI to merge of the last 100 merges of reversible pull requests, and
   10 minutes until 20 merges exist; the StateKeeper keeps the merge history in the `merge_times` table, so a restart
   keeps the green time. An irreversible pull request with green CI gets `owner-decision`. The other Causes keep fixed
   budgets, now in config. The text rule for an Engineer that asks went: the real dialog of conductor#121 replaced it.
7. **The StateKeeper owns the `stops` table.** It keeps one open Stop for each Card. It deletes Stops older than 56
   days once a day. conductor#94 adds the read for the TechLead, after the API of Card 7.

## Limits Until Card 8

Card 8 replaces the state line with webhooks and reads the real dialog. Until then:

- The Sensor sees only the newest line of a 10-second pass. It can give the end of a Stop to the wrong party.
- A tool that ends while a dialog is open ends the `owner-decision` Stop too early.
- Two hooks can race on the state line, and one asking line can get lost. A lock (`flock`) is the full fix.
- The writes of the Stops of one Clock Fact must end within 6 seconds (the Clock's 1-second interval plus the 5-second
  call timeout), or the next call to the StateKeeper fails. The Clock ticks each second on its own Poller since
  conductor#205; before, it ticked at the end of each 10-second Poller pass, and the limit was 15 seconds.

## Alternatives

- **Stops from the Card Facts only.** Rejected: they cannot tell `owner-decision` from `no-reason`.
- **Hooks in the clone's settings.** Rejected: the Engineer could commit them.
- **A log of every hook.** Rejected: the Stops need only the newest state.
- **A Rule for `card-dependency`.** Not now: such a Stop shows as `no-reason`, with the Engineer's last message.

## Consequences

- The Owner and the TechLead get data on why Cards stop before they build a fix.
- An Engineer that started before this change has no hooks, so Conductor records no Stop for it.
- A restart of Conductor started the merge Time budget again, until conductor#94 kept the green time in a table.
