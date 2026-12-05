# Conductor Roadmap

The order of Conductor's Cards comes from their dependencies in Gitea, not from a list written by hand.
Conductor draws [the dependency graph of the open Cards](http://127.0.0.1:3000/dendral/conductor/src/branch/roadmap-graph/ROADMAP-GRAPH.md)
from them each time a dependency changes or a Card closes (conductor#73). It writes the graph on its own branch,
`roadmap-graph`, so a redraw never moves master (conductor#161). To change the order, change a dependency in Gitea.
This file holds the order rule, and the open steps that the graph does not show yet, such as a step with no Card.
A Card's pull request deletes its own step from this file. Built steps live in the closed Cards and the decision log.

Each step depends on the one before it: it builds on it, not because they conflict.

[AGENTS.md, "Where each thing lives"](AGENTS.md#where-each-thing-lives) tells you where the Cards, the guides and the decision log are.
When a decision changes a step or adds one, update this file in the same pull request.

## The order rule

Conductor serves [the four goals](http://127.0.0.1:3000/dendral/guides/src/branch/master/goals.md)

## The path

- **RollBack:** Conductor switches back to the old copy when the new copy crashes (ui-and-operations.md, section 4).
  No Card yet.
- **The Gitea twin:** each test runs the real Gitea Adapter against its own stateful Gitea twin, so a change that breaks
  the Draft-to-Done flow fails CI ([conductor#63](http://127.0.0.1:3000/dendral/conductor/issues/63), open). Before conductor#84, so the flow that merges is tested.
- **The label scope names:** the label scope names (such as `type/`) before a second Check reads a label. The `Reversible`
  CheckStep of conductor#84 reads the label `Irreversible` in any case (conductor has `Irreversible`, the org has
  `irreversible`), and Conductor merges a green, reversible Card (ADR 0024). No Card yet.
- **The EngineerState Sensor:** the Engineer's Claude Code hooks reach the API as webhooks and become Facts, so Conductor knows working from idle
  ([card 121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor)](http://127.0.0.1:3000/dendral/conductor/issues/121), Draft).
- **The design reminder:** each time an Engineer takes WIP off, Conductor reminds it to bring the Card, the design doc and the decision log up to date
  ([card 13: Each time an Engineer takes WIP off, Conductor reminds it to bring the card, the design doc and the decision log up to date](http://127.0.0.1:3000/dendral/conductor/issues/13), open, a stub).
- **The lane view:** a LiveView page that shows, for each Card, what it does now and since when. The server sends the activity and its start time;
  the browser counts the timer. Each change of activity is recorded with its time. No history display yet. No Card yet.
- **After:** the check lists per type label (`priv/.../profiles/<label>.yaml`), with the first judgment check (the code review or the design review);
  then real checks, one at a time.

## Not placed yet

The guides and the decision log name these later Cards. Each gets a place on the path when its Card is filed.

- The TechLead's restart ([conductor#68](http://127.0.0.1:3000/dendral/conductor/issues/68)): the TechLead session restarts from its hand-off when its
  context fills, not on a clock. Deprioritized: Claude Code compacts at 400k tokens. Revisit when the Owner swaps the model provider.
- The risk Check ([conductor#70](http://127.0.0.1:3000/dendral/conductor/issues/70)): a docs-only diff already skips the checks in CI, so it waits until a Card needs it.
- The Engineer Commands for one Card: restart, swap the model, swap the harness and reset the connections of one Engineer.
  The other Engineers keep running. The harness has stop and start today (`stop-engineer`, `start-card`).
- `SpecValid` and `NoBlockers`, the missing CheckSteps of DraftToBuild (card-lifecycle.md), with the missing CheckSteps of the other Transitions ([conductor#122](http://127.0.0.1:3000/dendral/conductor/issues/122), Draft).
- An Engineer limit and its queue (card-lifecycle.md, "Which Card gets an Engineer").
- The Controls page for runtime Settings (ui-and-operations.md).
- The front door: one fixed address on port 4010, and a status command that names the working copy
  ([conductor#132](http://127.0.0.1:3000/dendral/conductor/issues/132), Draft).
- A message to the TechLead on a failed Deploy, after [card 97: Every Role and every webhook reaches Conductor through one API, and the Authenticator proves who sent it](http://127.0.0.1:3000/dendral/conductor/issues/97).
- A newer master commit stops a running Deploy.
- Conductor starts at boot (conductor#39, ADR 0009).

## Feature parity

Feature parity is the 35 Cards of the "Known breaks" list of
[card 138: Every design rule that is not built has a pending feature test that names its card, so the Owner burns the list down one card at a time](http://127.0.0.1:3000/dendral/conductor/issues/138).
When all 35 are closed, the code does what the guides say.

- **The graph:** [the roadmap graph](http://127.0.0.1:3000/dendral/conductor/src/branch/roadmap-graph/ROADMAP-GRAPH.md) shows these Cards.
  Their arrows are Gitea dependencies, as for every Card. A closed Card leaves the graph (the Owner, Fri 2026-12-04:
  "Once something is merged, it should disappear from the graph").
- **The order:** a Card that removes text or code goes first (the Owner, Fri 2026-12-04: "prioritize any cards that
  remove things"). Each removal Card blocks each Card that edits the same guide or module. The removal Cards are
  193, 194, 195, 196, 217, 218 and 219.
- **The burn-down:** the table counts the 35 Cards. The graph shows only the open ones.

| Date (EST) | Total | Closed | Open |
| --- | --- | --- | --- |
| Fri 2026-12-04 | 35 | 0 | 35 |

To add a row: count the closed Cards of the list on card 138, and add one row with the date. A Card added to the list adds one to Total.
