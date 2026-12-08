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

- **The Gitea twin:** each test runs the real Gitea Adapter against its own stateful Gitea twin, so a change that breaks
  the Draft-to-Done flow fails CI ([conductor#63](http://127.0.0.1:3000/dendral/conductor/issues/63), open). Before conductor#84, so the flow that merges is tested.
- **The EngineerState Sensor:** the Engineer's Claude Code hooks reach the API as webhooks and become Facts, so Conductor knows working from idle
  ([card 121: Conductor knows from the Engineer's hooks if it is working, idle or asking, with no state file (the EngineerState Sensor)](http://127.0.0.1:3000/dendral/conductor/issues/121), Draft).
- **The design reminder:** each time an Engineer takes WIP off, Conductor reminds it to bring the Card, the design doc and the decision log up to date
  ([card 13: Each time an Engineer takes WIP off, Conductor reminds it to bring the card, the design doc and the decision log up to date](http://127.0.0.1:3000/dendral/conductor/issues/13), open, a stub).
- **The lane view:** a LiveView page that shows, for each Card, what it does now and since when. The server sends the activity and its start time;
  the browser counts the timer. Each change of activity is recorded with its time. No history display yet. No Card yet.
- **After:** the check lists per type label (`priv/.../profiles/<label>.yaml`), with the first judgment check (the code review);
  then real checks, one at a time.

## Not placed yet

The guides and the decision log name these later Cards. Each gets a place on the path when its Card is filed.

- The TechLead's restart ([conductor#68](http://127.0.0.1:3000/dendral/conductor/issues/68)): the TechLead session restarts from its hand-off when its
  context fills, not on a clock. Replaced for now: the TechLead keeps one session through compaction
  ([conductor#362](http://127.0.0.1:3000/dendral/conductor/issues/362)). Revisit when the Owner swaps the model provider.
- The risk Check ([conductor#70](http://127.0.0.1:3000/dendral/conductor/issues/70)): a docs-only diff already skips the checks in CI, so it waits until a Card needs it.
- The reset of the connections of one Engineer: which outside tools and which files a reset renews. The restart and the
  swap of the model or the AI Coding Tool of one Engineer are built (`restart_engineer`, conductor#212).
- The form of the Controls page, with the Owner's login to the web app (ui-and-operations.md, section 3): card 203
  built the page read only.

## Feature parity

Feature parity is the Gitea milestone
[Feature parity](http://127.0.0.1:3000/dendral/conductor/milestone/1). It began as the "Known breaks" list of
[card 138: Every design rule that is not built has a pending feature test that names its card, so the Owner burns the list down one card at a time](http://127.0.0.1:3000/dendral/conductor/issues/138),
which stays the history. The milestone is the live set: a Card joins the release when it gets the milestone. When all
its Cards are closed, the code does what the guides say.

- **The graph:** [the roadmap graph](http://127.0.0.1:3000/dendral/conductor/src/branch/roadmap-graph/ROADMAP-GRAPH.md) shows only
  the open Cards of the milestone (conductor#302). Their arrows are Gitea dependencies, as for every Card. A closed Card
  leaves the graph (the Owner, Fri 2026-12-04: "Once something is merged, it should disappear from the graph"). A
  Card outside the milestone that one of them waits on gets no node: the list under the graph names it.
- **The order:** a Card that removes text or code goes first (the Owner, Fri 2026-12-04: "prioritize any cards that
  remove things"). Each removal Card blocks each Card that edits the same guide or module. The removal Cards are
  193, 194, 195, 196, 217, 218 and 219.
- **The burn-down:** the first line of the roadmap graph counts the milestone: its total, closed and open Cards. The Progress page (`/progress`, conductor#182) shows one row of the count for each of the last 30 days, next to the roadmap graph.
  Conductor redraws it when a Card of the milestone closes.
