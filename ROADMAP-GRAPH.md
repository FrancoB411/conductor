Drawn by hand on Thu 2026-12-03, 4:40 PM EST, from the Gitea dependencies, until conductor#73 draws it.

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
  n40["#40 Blue/Green deploy on each merge (in Review)"]
  n46["#46 Landing page on port 4010 (no column)"]
  n49["#49 A failed check tries to pass; stop only for a person's decision (no column)"]
  n52["#52 Landing page: why leave Claude working (no column)"]
  n53["#53 Record each Card stop and its cause (in Review)"]
  n55["#55 One shared guides repo (in Review)"]
  n57["#57 Engineer works from the latest Card state (no column)"]
  n68["#68 TechLead restarts when its context fills (no column)"]
  n72["#72 Tool policy with refusals and grants (no column)"]
  n73["#73 Conductor redraws ROADMAP-GRAPH.md (no column)"]
  n78["#78 Communication follows the style guide (Draft)"]
  n81["#81 Each AI session gets its context at each start (Draft)"]
  n83["#83 Each Card shows its activity; a Delay alerts the Owner (Draft)"]
  n94["#94 TechLead reads the Punch list through the API; merge budget from history (Draft)"]
  n97["#97 One API for every Role and webhook, with the Authenticator (in Review)"]
  n107["#107 Each Engineer runs as its own Linux user (Draft)"]
  n109["#109 A migration runs after the hand-over (Draft)"]
  n110["#110 The server log rotates at a fixed size (Draft)"]
  dp738["Dendral-Platform#738 TechLead start loads the newest hand-off (no column)"]
  dp741["Dendral-Platform#741 TechLead start prints the shared guides (no column)"]
  dp742["Dendral-Platform#742 Gitea webhooks reach Conductor on the workstation (no column)"]
  c8["C8 EngineerState Sensor (no Card)"]
  c9["C9 Lane view (no Card)"]
  after["After: check lists (no Card)"]

  n40 --> n97
  n40 --> n73
  n40 --> n109
  n40 --> n110
  n97 --> n94
  n97 --> n107
  n97 --> n72
  n97 --> n68
  n97 --> dp742
  n53 --> n94
  n53 --> n57
  n53 --> n49
  n55 --> n78
  n55 --> dp741
  n72 --> n13
  n72 --> n83
  n72 --> n57
  n57 --> n49
  n46 --> n52
  dp738 --> n81
  n97 --> c8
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
    n75["#75 One module for every tmux call (Draft)"]
    n79["#79 ObanUniqueJob runs only the new move Command (in Review)"]
    n86["#86 Agents name a Card by number and Title (Draft)"]
    n98["#98 Conductor sees a move back to Draft (Draft)"]
    n99["#99 Each repo names its own locked files (Draft)"]
    n103["#103 A Card in Build with no Engineer gets one (Draft)"]
    n106["#106 Parallel Cards never pick the same decision number (Draft)"]
    n108["#108 A cancelled CI run is not red CI (Draft)"]
    at28["app-template#28 Only production code ships; test helpers in test/support (in Build)"]
    n51 ~~~ n54 ~~~ n58 ~~~ n59 ~~~ n70
    n75 ~~~ n79 ~~~ n86 ~~~ n98 ~~~ n99
    n103 ~~~ n106 ~~~ n108 ~~~ at28
  end

  classDef draft fill:#e5e5e5,color:#000
  classDef build fill:#fff2a8,color:#000
  classDef review fill:#c8f0c8,color:#000
  classDef nocolumn fill:#ffffff,color:#000
  classDef ready stroke-width:4px
  class n13,n78,n81,n83,n94,n107,n109,n110,n75,n86,n98,n99,n103,n106,n108 draft
  class at28 build
  class n40,n53,n55,n97,n79 review
  class n46,n49,n52,n57,n68,n72,n73,dp738,dp741,dp742,n51,n54,n58,n59,n70,c8,c9,after nocolumn
  class n40,n46,n53,n55,dp738,n51,n54,n58,n59,n70,n75,n79,n86,n98,n99,n103,n106,n108,at28 ready
```

## Cards with no edge

These open Cards wait on nothing open and block nothing, so they stand in the grid at the bottom of the graph. Each one can go into Build now.

- #51 Decision records view (gated) (no column)
- #54 Checks on the pull request; old words out (no column)
- #58 End the Engineer when its Card is done (no column)
- #59 Action log with reasons (no column)
- #70 Risk Check ranks the Ready Cards (no column)
- #75 One module for every tmux call (Draft)
- #79 ObanUniqueJob runs only the new move Command (in Review)
- #86 Agents name a Card by number and Title (Draft)
- #98 Conductor sees a move back to Draft (Draft)
- #99 Each repo names its own locked files (Draft)
- #103 A Card in Build with no Engineer gets one (Draft)
- #106 Parallel Cards never pick the same decision number (Draft)
- #108 A cancelled CI run is not red CI (Draft)
- app-template#28 Only production code ships; test helpers in test/support (in Build)

## Cards of other repos

- app-template#28 is on the Conductor Board, in Build. It has no edge.
- Dendral-Platform#738 is open. conductor#81 waits on it in Gitea.
- Dendral-Platform#741 is open. It waits on conductor#55 in Gitea.
- Dendral-Platform#742 is open. It waits on conductor#97 in Gitea.

## Layers

Layer 0 waits on nothing open. A node in layer k waits only on nodes in lower layers.

| Layer | Nodes |
|---|---|
| 0 | #40, #46, #51 (gated), #53, #54, #55, #58, #59, #70, #75, #79, #86, #98, #99, #103, #106, #108, app-template#28, Dendral-Platform#738 |
| 1 | #52, #73, #78, #81, #97, #109, #110, Dendral-Platform#741 |
| 2 | #72, #94, #107, Dendral-Platform#742, C8 |
| 3 | #13, #57, #68, #83, C9 |
| 4 | #49, After |

## Cycles

The graph has no cycle.

## Longest chain

#40 → #97 → #72 → #57 → #49 (five steps).
#40 → #97 → C8 → #57 → #49 and #40 → #97 → C8 → C9 → After are as long.

## Steps with no Card

These steps of [ROADMAP.md](ROADMAP.md) have no Card yet. C8, C9 and After are nodes in the graph, with the edges that ROADMAP.md gives.

- C8: the EngineerState Sensor. It needs the API of conductor#97.
- C9: the lane view. It comes after C8.
- After: the check lists per type label. It comes after C9.
- The label scope names: ROADMAP.md gives this step no edge to an open Card, so the graph does not show it.
