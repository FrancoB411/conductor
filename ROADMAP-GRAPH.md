Drawn by hand on Wed 2026-12-02, 11:30 PM EST, from the Gitea dependencies, until conductor#73 draws it.

# Roadmap Graph

An arrow `A --> B` means B waits on A.
An edge between two Cards is a Gitea issue dependency. An edge from a step with no Card (6b, C7, C8, C9, After) comes from [ROADMAP.md](ROADMAP.md) or from the Card's text, because Gitea holds dependencies between issues only.
A closed Card has no node, and its edges go.
A node with a thick border waits on nothing open (layer 0): it can go into Build now. "(in Build)" marks a Card that is in Build already.
The graph, layers, cycles and longest chain come from Erlang's `:digraph` and `:digraph_utils` (topsort, cyclic strong components).
The design of this file: [conductor#73](http://127.0.0.1:3000/dendral/conductor/issues/73).

```mermaid
flowchart LR
  n13["#13 Remind the Engineer to update card, design doc and decision log"]
  n40["#40 Blue/Green deploy on each merge"]
  n46["#46 Landing page on port 4010"]
  n49["#49 A failed check tries to pass; stop only for a person's decision"]
  n52["#52 Landing page: why leave Claude working"]
  n53["#53 Record each Card stop and its cause (in Build)"]
  n55["#55 One shared guides repo (in Build)"]
  n57["#57 Engineer works from the latest Card state"]
  n68["#68 TechLead restarts when its context fills"]
  n72["#72 Tool policy with refusals and grants"]
  n73["#73 Conductor redraws ROADMAP-GRAPH.md"]
  n78["#78 Communication follows the style guide"]
  n81["#81 Each AI session gets its context at each start"]
  n77["#77 GitHost Adapter adds a Card to a Board column (in Build)"]
  n83["#83 Each Card shows its activity; a Delay alerts the Owner"]
  n94["#94 TechLead reads the Punch list through the API; merge budget from history"]
  dp738["Dendral-Platform#738 TechLead start loads the newest hand-off"]
  s6b["6b Automatic merge (no Card)"]
  c7["C7 API with the Authenticator (no Card)"]
  c8["C8 EngineerState Sensor (no Card)"]
  c9["C9 Lane view (no Card)"]
  after["After: check lists (no Card)"]

  n72 --> n13
  n77 --> n49
  n53 --> n94
  c7 --> n94
  n57 --> n49
  n53 --> n49
  n46 --> n52
  n72 --> n57
  n53 --> n57
  n40 --> n73
  dp738 --> n81
  n55 --> n78
  n72 --> n83
  c7 --> c8
  c7 --> n72
  c7 --> n68
  c8 --> n68
  c8 --> c9
  c8 --> n57
  s6b --> after
  s6b --> n73

  classDef ready stroke-width:4px
  class n40,n46,n53,n55,n77,dp738,c7,s6b ready
```

## Cards with no edge

These open Cards wait on nothing and block nothing, so the graph leaves them out. Each one can go into Build now.

- #51 Decision records view (gated)
- #54 Checks on the pull request; old words out
- #58 End the Engineer when its Card is done
- #59 Action log with reasons
- #70 Risk Check ranks the Ready Cards
- #75 One module for every tmux call
- #79 ObanUniqueJob runs only the new move Command (it waits on no count now)
- #84 The Owner approves only the move into Build and the merge (in Build)
- #86 Agents name a Card by number and Title
- #88 The test level tag guides, not gates
- #96 An Engineer never waits on the auto-mode setup dialog

Dendral-Platform#738 is a Card of another repo. It is open, and conductor#81 waits on it in Gitea.

## Layers

Layer 0 waits on nothing open. A node in layer k waits only on nodes in lower layers.

| Layer | Nodes |
|---|---|
| 0 | #40, #46, #51 (gated), #53, #54, #55, #58, #59, #70, #75, #77, #79, #84, #86, #88, #96, Dendral-Platform#738, 6b, C7 |
| 1 | #52, #72, #73, #78, #81, #94, C8, After |
| 2 | #13, #57, #68, #83, C9 |
| 3 | #49 |

## Cycles

The graph has no cycle.

## Longest chain

C7 → C8 → #57 → #49 (four steps).
C7 → #72 → #57 → #49 is as long.

## Steps with no Card

These steps of [ROADMAP.md](ROADMAP.md) have no Card yet. They are nodes in the graph, with the edges that ROADMAP.md gives.

- 6b: the automatic merge.
- C7: the API with the Authenticator.
- C8: the EngineerState Sensor.
- C9: the lane view.
- After: the check lists per type label.
