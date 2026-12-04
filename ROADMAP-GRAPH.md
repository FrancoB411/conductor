Drawn by hand on Fri 2026-12-04, 12:20 AM EST, from the Gitea dependencies, until conductor#73 draws it.

# Roadmap Graph

An arrow `A --> B` means B waits on A.
An edge between two Cards is a Gitea issue dependency. An edge from a step with no Card (C8, C9, After) comes from [ROADMAP.md](ROADMAP.md), because Gitea holds dependencies between issues only.
A closed Card has no node, and its edges go.
Each open Card is a node. The Cards with no edge stand in the grid "Cards with no edge" at the bottom.
Each node shows the Card's column on the Conductor Board: "(Draft)", "(in Build)", "(in Review)", or "(no column)" for a Card that is on no column.
The fill shows the column too: grey for Draft, yellow for Build, green for Review, white for no column.
A node with a thick border waits on nothing open (layer 0): it can go into Build now.
The graph, layers and cycles come from a topological sort of the Gitea dependencies.
The design of this file: [conductor#73](http://127.0.0.1:3000/dendral/conductor/issues/73).

```mermaid
flowchart LR
  n13["#13 Remind the Engineer to update card, design doc and decision log (Draft)"]
  n46["#46 Landing page on port 4010 (no column)"]
  n49["#49 A failed check tries to pass; stop only for a person's decision (no column)"]
  n52["#52 Landing page: why leave Claude working (no column)"]
  n57["#57 Engineer works from the latest Card state (no column)"]
  n68["#68 TechLead restarts when its context fills (no column)"]
  n72["#72 Tool policy with refusals and grants (in Review)"]
  n81["#81 Each AI session gets its context at each start (Draft)"]
  n83["#83 Each Card shows its activity; a Delay alerts the Owner (Draft)"]
  n117["#117 Record each Engineer session's exit and token counts, even after a crash (Draft)"]
  dp738["Dendral-Platform#738 TechLead start loads the newest hand-off (no column)"]
  c8["C8 EngineerState Sensor (no Card)"]
  c9["C9 Lane view (no Card)"]
  after["After: check lists (no Card)"]

  n72 --> n13
  n72 --> n83
  n72 --> n57
  n72 --> n117
  n57 --> n49
  n46 --> n52
  dp738 --> n81
  c8 --> n68
  c8 --> c9
  c8 --> n57
  c9 --> after

  subgraph grid["Cards with no edge"]
    n51["#51 Decision records view (gated) (no column)"]
    n54["#54 Checks on the pull request; old words out (no column)"]
    n58["#58 End the Engineer when its Card is done (no column)"]
    n59["#59 Action log with reasons (no column)"]
    n70["#70 Risk Check ranks the Ready Cards (no column)"]
    n73["#73 Conductor redraws ROADMAP-GRAPH.md (no column)"]
    n75["#75 One module for every tmux call (Draft)"]
    n78["#78 Communication follows the style guide (Draft)"]
    n94["#94 TechLead reads the Punch list through the API; merge budget from history (Draft)"]
    n99["#99 Each repo names its own locked files (Draft)"]
    n106["#106 Parallel Cards never pick the same decision number (in Build)"]
    n107["#107 Each Engineer runs as its own Linux user (Draft)"]
    n108["#108 A cancelled CI run is not red CI (in Review)"]
    n109["#109 A migration runs after the hand-over (Draft)"]
    n110["#110 The server log rotates at a fixed size (Draft)"]
    n114["#114 A new Erlang or Elixir version goes live with no restart by hand (no column)"]
    n115["#115 All settings from Conductor's own .env (Draft)"]
    n118["#118 A local mix test never writes the real token folder (Draft)"]
    n119["#119 CI fails a shortcut tag with no upgrade Card (in Build)"]
    at28["app-template#28 Only production code ships; test helpers in test/support (in Build)"]
    at35["app-template#35 A new app lists its settings in .env.example (Draft)"]
    n51 ~~~ n54 ~~~ n58 ~~~ n59 ~~~ n70 ~~~ n73 ~~~ n75
    n78 ~~~ n94 ~~~ n99 ~~~ n106 ~~~ n107 ~~~ n108 ~~~ n109
    n110 ~~~ n114 ~~~ n115 ~~~ n118 ~~~ n119 ~~~ at28 ~~~ at35
  end

  classDef draft fill:#e5e5e5,color:#000
  classDef build fill:#fff2a8,color:#000
  classDef review fill:#c8f0c8,color:#000
  classDef nocolumn fill:#ffffff,color:#000
  classDef ready stroke-width:4px
  class n13,n81,n83,n117,n75,n78,n94,n99,n107,n109,n110,n115,n118,at35 draft
  class n106,n119,at28 build
  class n72,n108 review
  class n46,n49,n52,n57,n68,dp738,n51,n54,n58,n59,n70,n73,n114,c8,c9,after nocolumn
  class n46,n72,dp738,c8,n51,n54,n58,n59,n70,n73,n75,n78,n94,n99,n106,n107,n108,n109,n110,n114,n115,n118,n119,at28,at35 ready
```

## Cards with no edge

These open Cards wait on nothing open and block nothing, so they stand in the grid at the bottom of the graph. Each one can go into Build now.

- #51 Decision records view (gated) (no column)
- #54 Checks on the pull request; old words out (no column)
- #58 End the Engineer when its Card is done (no column)
- #59 Action log with reasons (no column)
- #70 Risk Check ranks the Ready Cards (no column)
- #73 Conductor redraws ROADMAP-GRAPH.md (no column)
- #75 One module for every tmux call (Draft)
- #78 Communication follows the style guide (Draft)
- #94 TechLead reads the Punch list through the API; merge budget from history (Draft)
- #99 Each repo names its own locked files (Draft)
- #106 Parallel Cards never pick the same decision number (Draft)
- #107 Each Engineer runs as its own Linux user (Draft)
- #108 A cancelled CI run is not red CI (in Review)
- #109 A migration runs after the hand-over (Draft)
- #110 The server log rotates at a fixed size (Draft)
- #114 A new Erlang or Elixir version goes live with no restart by hand (no column)
- #115 All settings from Conductor's own .env (Draft)
- #118 A local mix test never writes the real token folder (Draft)
- #119 CI fails a shortcut tag with no upgrade Card (in Build)
- app-template#28 Only production code ships; test helpers in test/support (in Build)
- app-template#35 A new app lists its settings in .env.example (Draft)

## Cards of other repos

- app-template#28 is on the Conductor Board, in Build. It has no edge.
- app-template#35 is on the Conductor Board, in Draft. It has no edge.
- Dendral-Platform#738 is open. conductor#81 waits on it in Gitea.
- Dendral-Platform#741 is open, but it has no node: it waited only on conductor#55, which is closed, and it is not on the Conductor Board.
- Dendral-Platform#742 is open, but it has no node: it waited only on conductor#97, which is closed, and it is not on the Conductor Board.

## Layers

Layer 0 waits on nothing open. A node in layer k waits only on nodes in lower layers.

| Layer | Nodes |
|---|---|
| 0 | #46, #51 (gated), #54, #58, #59, #70, #72, #73, #75, #78, #94, #99, #106, #107, #108, #109, #110, #114, #115, #118, #119, app-template#28, app-template#35, Dendral-Platform#738, C8 |
| 1 | #13, #52, #57, #68, #81, #83, #117, C9 |
| 2 | #49, After |

## Cycles

The graph has no cycle.

## Longest chain

#72 → #57 → #49 (three steps).
C8 → #57 → #49 and C8 → C9 → After are as long.

## Steps with no Card

These steps of [ROADMAP.md](ROADMAP.md) have no Card yet. C8, C9 and After are nodes in the graph, with the edges that ROADMAP.md gives.

- C8: the EngineerState Sensor. It needed the API of conductor#97, which is closed, so it waits on nothing open. It needs a Card before it can go into Build. conductor#57 and conductor#68 wait on it.
- C9: the lane view. It comes after C8.
- After: the check lists per type label. It comes after C9.
- RollBack and the label scope names: ROADMAP.md gives these steps no edge to an open Card, so the graph does not show them.
