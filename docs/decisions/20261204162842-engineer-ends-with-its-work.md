# Conductor Ends the Engineer of a Card Whose Work Ended

## Context

conductor#58 makes Conductor end the Engineer of a Card in Done, and of a Card that the Owner takes off the Board.
Before it, Conductor had no Command that ended an Engineer, so the Engineers of merged Cards stayed in the Owner's
sidebar until the Owner deleted their sessions by hand. The old harness had a finish step; its known bugs are listed on
the Card ("Do not copy").

The CommandPicker's `pick/2` has laws that Lean checks (ADR 0023). The Lean lemmas spell out each field of the
`CardChanged` Event, so a new field of that Event breaks their proofs. The Engineer's `tmux` session outlives a
restart of Conductor (ADR 0005), so no OTP supervisor owns it. And the Board Sensor sent no Fact for a Card that the
Owner took off the Board, so the Card kept its last column.

## Decision

The Engineer of conductor#58 decided:

- **A new Event, `WorkEnded`.** The StateKeeper publishes it when the work of a Card ends (its Walk gives Done, or its
  column is none), and again when a later `Engineers` Fact first names a running Engineer of such a Card. It carries
  whether the Engineer runs. The CommandPicker picks the Stop Command from it in `stop/1`, outside `pick/2`, so the laws
  and the `CardChanged` Event stay as they are.
- **The StateKeeper marks the running Engineers in memory.** After a restart, no Card's Engineer is marked until the
  first `Engineers` Fact, so that Fact publishes the Event again. A Stop Command that waited in ObanUniqueJob before the
  restart runs after it, because Oban keeps it in SQLite.
- **One Stop Command for each Card.** Its fingerprint is `<card>:stop_engineer`, so ObanUniqueJob runs it once.
- **A Card off the Board gets a `Column` Fact of no column.** The StateKeeper saves the column as none, so the Card
  leaves `StateKeeper.cards_in/1`, and a restart ends its work again. This removes the shortcut `sc-303f6b27`.
- **The EventBus cancels the queued Commands of a Card off the Board**, but its Stop Command, before it hands the Stop
  Command to ObanUniqueJob. A Card in Done keeps its queued Commands, such as the move into Done.
- **The Claude Code Engineer ends the way a person ends it.** It types `/exit` and Enter, waits up to `stop_wait`
  (20 s), and runs `tmux kill-session` only when Claude Code did not quit. A signal tells claude.ai nothing, and the
  sidebar entry then stays (Card, bug 1).
- **The clone goes, unless it holds work that is not pushed.** The Owner picked this (Card, "Decided", option A). Work
  that is not pushed is a change that is not committed, or a commit that no remote branch holds. The check reads what
  the clone pushed, never the commit IDs of the merge, so a rebase keeps no clone (Card, bugs 5 and 6). A clone with
  such work stays, with a warning. The trust entry of the clone in `~/.claude.json` goes with the clone.
- **CommandModules does not name the Scope.** Each Command module matches the Scope itself, so CommandModules stays
  within Credo's 10 module dependencies with the new Command.

## Consequences

- A Card that the Owner takes off the Board and puts back later gets no new Engineer and no second Stop: StartEngineer
  and the Stop Command each run once for each Card. The Engineer Commands Card owns a restart of one Engineer.
- A Card off the Board whose Engineer does not run has its queued Commands cancelled all the same.
- No script reads the Owner's sidebar. The TechLead checks it with `ListAgents` after the first merge.
