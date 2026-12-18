# Conductor Starts the TechLead as One More Session of the AI Session Adapter

**Status:** accepted. The Owner decided that Conductor starts and restarts the TechLead with the tools that start an
Engineer, and that `TECH_LEAD=off` is the one flag, in
[card 291: Conductor starts the TechLead and restarts it from its hand-off with the same tools as an Engineer, so a TechLead runs wherever Conductor runs](https://git.dendral.net/dendral/conductor/issues/291).
The Engineer of that Card chose items 2 to 4, against the alternatives below. The Owner checks them at the pull
request review.

## Context

The harness started the Dendral TechLead, and restarted it from its hand-off. An open-source user has no harness, so
Conductor gave them no TechLead. The TechLead also ran outside `tmux`, so Conductor could not type into it.

## Decision

1. **The TechLead is a session of the AI Session Adapter.** Each tool's `start/2`, `restart/3`, `end_session/1`,
   `tell/2`, `between_turns?/1` and `running?/1` take `:tech_lead` as they take a Card. Claude Code runs it as the
   Linux user of Conductor, in `<folder>/tech-lead`, in the `tmux` session `tech-lead`, with Remote Control under that
   name. A new tool in the config starts the TechLead with no TechLead code of its own.
2. **The session is the key, not a Card.** The Adapter names the TechLead with the atom `:tech_lead`, and its jobs name
   the key `tech-lead`. Rejected: new callbacks for the TechLead only, which each tool would have to write twice.
3. **The CommandPicker picks `StartTechLead` once for each absence.** The Engineers Sensor says whether the TechLead's
   session runs, and the StateKeeper publishes `TechLeadMissing` when a Fact first finds it missing. The fingerprint
   holds the Clock time of that Fact. Rejected: a start at each Poller pass while the TechLead is missing, which keeps
   one job for each pass in the jobs table. The ceiling: a TechLead that ends again before the next pass sees it
   running gets no second start until it runs once more; the Owner or the TechLead sends `restart_tech_lead`.
4. **The Sensor reads the flag.** With `TECH_LEAD=off` the Sensor does not ask for the session, so no Event and no
   job comes. Rejected: a check in the Command only, which keeps a job that does nothing.

## Consequences

- Each install with an AI Coding Tool in its config gets a running TechLead; a new install's TechLead introduces
  itself to the Owner.
- The TechLead restarts from its hand-off with `restart_tech_lead`, which replaces the restart through the harness.
- The TechLead's session outlives a restart of Conductor, as each Engineer's does
  ([0009](0009-start-command.md)).
