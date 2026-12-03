# Conductor Roadmap

This file is the one place for the order of Conductor's Cards. A Card holds one step; this file holds the path.
This file holds open steps only. To pick the next Card, take the first step.
A Card's pull request deletes its own step from this file. Built steps live in the closed Cards and the decision log.
[The dependency graph of the open Cards](ROADMAP-GRAPH.md).

Each step depends on the one before it: it builds on it, not because they conflict.

[AGENTS.md, "Where each thing lives"](AGENTS.md#where-each-thing-lives) tells you where the Cards, the guides and the decision log are.
When a decision changes a step or adds one, update this file in the same pull request.

## The order rule

Conductor serves four goals: speed, fewer bugs, legibility and reproducibility. Speed comes first.
Speed gives spare bandwidth, and that bandwidth lets one Card in four always serve one of the other three goals.

## The path

- **RollBack:** Conductor rolls back to the old copy when the new copy crashes after it takes the lock
  (ui-and-operations.md, section 4). No Card yet.
- **The Gitea twin:** each test runs the real Gitea Adapter against its own stateful Gitea twin, so a change that breaks
  the Draft-to-Done flow fails CI ([conductor#63](http://127.0.0.1:3000/dendral/conductor/issues/63), open). Before Card 6b, so the flow that merges is tested.
- **Card 6b, the automatic merge:** the `Reversible` Check, so a Card with `flag/irreversible` waits for the Owner before it merges,
  and the label scope names (`type/`, `flag/`) before any Check reads a label. Conductor merges a green, revertible Card (ADR 0005, item 7). No Card yet.
- **Card 7, the API with the Authenticator:** the door. Roles and Engineer hooks reach Conductor through it, and the Authenticator proves who each one is.
  The Authorizer of Card 3 stays the gate. Webhooks replace the 10 s reconcile here (ADR 0005, decision 4). No Card yet.
- **The tool policy:** each command of the TechLead or an Engineer passes the Authorizer policy before it runs; a refusal names its tool,
  and the Owner lifts one with a grant (ADR 0020) ([conductor#72](http://127.0.0.1:3000/dendral/conductor/issues/72), open). It needs the API of Card 7.
- **Card 8, the EngineerState Sensor:** the Engineer's Claude Code hooks reach the API as webhooks and become Facts, so Conductor knows working from idle. No Card yet.
- **Card 8.1, the design reminder:** each time an Engineer takes WIP off, Conductor reminds it to bring the Card, the design doc and the decision log up to date
  ([conductor#13](http://127.0.0.1:3000/dendral/conductor/issues/13), open, a stub).
- **Card 9, the lane view:** a LiveView page that shows, for each Card, what it does now and since when. The server sends the activity and its start time;
  the browser counts the timer. Each change of activity is recorded with its time. No history display yet. No Card yet.
- **After:** the check lists per type label (`priv/.../profiles/<label>.yaml`), with the first judgment check (the code review or the design review);
  then real checks, one at a time.

## Not placed yet

The guides and the decision log name these later Cards. Each gets a place on the path when its Card is filed.

- The TechLead's restart ([conductor#68](http://127.0.0.1:3000/dendral/conductor/issues/68)): the TechLead session restarts from its hand-off when its
  context fills, not on a clock. Deprioritized: Claude Code compacts at 400k tokens. Revisit when the Owner swaps the model provider.
- The risk Check ([conductor#70](http://127.0.0.1:3000/dendral/conductor/issues/70)): a docs-only diff already skips the checks in CI, so it waits until a Card needs it.
- The Engineer Commands for one Card: stop, restart, swap the model, swap the harness and reset the connections of one Engineer.
  The other Engineers keep running. The harness has stop and start today (`stop-engineer`, `start-card`).
- `SpecValid` and `NoBlockers`, the missing CheckSteps of DraftToBuild (card-lifecycle.md).
- The `Building` label goes when an Engineer stops, and the Owner's withdraw to Draft (ADR 0005, Consequences).
- An Engineer limit and its queue (card-lifecycle.md, "Which Card gets an Engineer").
- The Controls page for runtime Settings (ui-and-operations.md).
- The front door: one fixed address for the Owner on port 4010, and a status command that names the working copy.
- A message to the TechLead on a failed Deploy, after Card 7 (the API).
- A newer master commit stops a Deploy that runs.
- The log of a copy rotates at a fixed size: the copy that a Deploy starts writes its server output to its build log,
  which has no bound yet ([conductor#110](http://127.0.0.1:3000/dendral/conductor/issues/110), open).
- Migrations run after the hand-over: the standby migrates the live database before its smoke test, so each migration
  must only expand ([conductor#109](http://127.0.0.1:3000/dendral/conductor/issues/109), open).
- Conductor starts at boot, after the workstation move (conductor#39, ADR 0009).
