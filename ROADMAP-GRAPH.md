Drawn by hand on Wed 2026-12-02, 5:15 PM EST, from the Gitea dependencies, until conductor#73 draws it.

# Roadmap Graph

An arrow `A --> B` means B waits on A.
Each edge is a Gitea issue dependency between two open Cards. The Card prose gives no edge.
A closed Card has no node, and its edges go.
A green node waits on no open Card (layer 0): it can go into Build now.
The graph, layers, cycles and longest chain come from Erlang's `:digraph` and `:digraph_utils` (topsort, cyclic strong components).
The design of this file: [conductor#73](http://127.0.0.1:3000/dendral/conductor/issues/73).

```mermaid
flowchart LR
  n13["#13 Remind the Engineer to update card, design doc and decision log"]
  n40["#40 Blue/Green deploy on each merge"]
  n46["#46 Landing page on port 4010"]
  n49["#49 A failed check tries to pass; stop only for a person's decision"]
  n51["#51 Decision records view (gated)"]
  n52["#52 Landing page: why leave Claude working"]
  n53["#53 Record each Card stop and its cause"]
  n54["#54 Checks on the pull request; old words out"]
  n55["#55 One shared guides repo"]
  n57["#57 Engineer works from the latest Card state"]
  n58["#58 End the Engineer when its Card is done"]
  n59["#59 Action log with reasons"]
  n68["#68 TechLead restarts when its context fills"]
  n70["#70 Risk Check ranks the Ready Cards"]
  n72["#72 Tool policy with refusals and grants"]
  n73["#73 Conductor redraws ROADMAP-GRAPH.md"]
  n75["#75 One module for every tmux call"]
  n77["#77 GitHost Adapter adds a Card to a Board column"]
  n78["#78 Communication follows the style guide"]
  n79["#79 ObanUniqueJob runs only the new move Command"]
  n81["#81 Each AI session gets its context at each start"]
  n83["#83 Each Card shows its activity; a Delay alerts the Owner"]
  n84["#84 The Owner approves only the move into Build and the merge"]
  n86["#86 Agents name a Card by number and Title"]
  n88["#88 The test level tag guides, not gates"]
  dp738["Dendral-Platform#738 TechLead start loads the newest hand-off"]

  n72 --> n13
  n57 --> n49
  n53 --> n49
  n46 --> n52
  n72 --> n57
  n53 --> n57
  n40 --> n73
  dp738 --> n81

  classDef ready fill:#d4f7d4,stroke:#2e7d32,stroke-width:2px
  class n40,n46,n51,n53,n54,n55,n58,n59,n68,n70,n72,n75,n77,n78,n79,n83,n84,n86,n88,dp738 ready
```

Dendral-Platform#738 is a Card of another repo. It is open, and conductor#81 waits on it in Gitea.

## Layers

Layer 0 waits on no open Card. A node in layer k waits only on nodes in lower layers.

| Layer | Nodes |
|---|---|
| 0 | #40, #46, #51 (gated), #53, #54, #55, #58, #59, #68, #70, #72, #75, #77, #78, #79, #83, #84, #86, #88, Dendral-Platform#738 |
| 1 | #13, #52, #57, #73, #81 |
| 2 | #49 |

## Cycles

The graph has no cycle.

## Longest chain

#72 → #57 → #49 (three Cards).
#53 → #57 → #49 is as long.

## Steps with no Card

These steps of [ROADMAP.md](ROADMAP.md) have no Card, so they have no Gitea dependency and no node in the graph.

- 6b: the automatic merge.
- C7: the API with the Authenticator.
- C8: the EngineerState Sensor.
- C9: the lane view.
- After: the check lists per type label.
