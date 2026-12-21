# Conductor Starts a Dead Engineer Again

**Status:** accepted. The Owner chose option A on 2026-12-21, after the reboot of that night, in
[card 654: Conductor starts the Engineer of a Card again when its session ended while the work goes on](https://git.dendral.net/dendral/conductor/issues/654).
The Engineer of card 654 chose the end key and the crash bound below while it built the Card. This record replaces
item 3 of [Engineers start from the Build queue](20261207234749-engineers-start-from-the-build-queue.md): "A Card
waits until its Engineer starts once". The rest of that record stays.

## Context

The workstation rebooted on 2026-12-21, 00:29-00:45 EST. The Engineers of five Cards died in the reboot. Conductor
came back, removed their Building labels, and started no Engineer for them. Each Card had a kept StartEngineer job
with the fingerprint `<card>:start_engineer`, so ObanUniqueJob refused a second start. The TechLead found the five
Cards by a process list and restarted them by hand. The Owner's goal of 2026-12-20: a reboot brings back every
Engineer with no human step.

## Decision

1. **Conductor starts the Engineer again by itself (option A, the Owner).** A Card in Build whose work goes on and
   whose session ended waits in the Build queue again, at its Board place. `CommandPicker.admit/1` starts it within
   the Engineer limit, in the Card's own clone.
   - Rejected, option B: a to-do item for the TechLead, who sends `restart_engineer`. It needs a running TechLead, and
     it adds a step after each reboot.
2. **Each start is keyed by the session that it follows (the Engineer).** `CommandPicker.after_end/2` gives the
   fingerprint `<card>:start_engineer:<end>`. The end is the job id of the Card's newest start that ran. A first start
   keeps `<card>:start_engineer`, so the jobs that were saved before still match.
   - Rejected: the issue time that the Stop Command's `<card>:engineer-ended:<end>` names, which the Card proposed.
     Conductor learns a new issue time only at a Board read. An Engineer that dies twice between two reads would get
     the same key, and ObanUniqueJob would refuse its second start.
3. **A crash bound stops a Card that kills its Engineer at each start (the Engineer).** When Conductor started a
   Card's Engineer 4 times in a row and each of the first 3 sessions ended within 30 minutes of its start, the Card
   waits no more. A new Cause, `engineer-keeps-dying`, asks the TechLead. A restart by the TechLead starts the count
   again.
   - Rejected: no bound. Such a Card takes a place of the Engineer limit again and again.

## Consequences

- A reboot or a crash brings back each Engineer whose Card's work goes on, in Board order, with no human step.
- `guides/architecture/card-lifecycle.md` states the new rule: "A Card whose work goes on has an Engineer, or waits
  in the Build queue for one".
- The EngineerQueue reads the kept start jobs at each pass (`ObanUniqueJob.Remover.starts/0`): one read for each
  pass, not one for each Card.
- `admit/1` and its laws stay as they are. The EventBus calls `after_end/2` after it, and a new law checks that the
  pair never starts more Engineers than the limit.
- A Card whose Engineer dies more than 30 minutes after each start never meets the bound, and gets a new start each
  time. The Engineer limit still bounds those starts.
