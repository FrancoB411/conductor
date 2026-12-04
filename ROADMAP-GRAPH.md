Drawn by hand on Fri 2026-12-04, 10:18 AM EST, from the Gitea dependencies, until conductor#73 draws it.

# Roadmap Graph

An arrow `A --> B` means B waits on A.
A solid arrow is a Gitea issue dependency.
A dotted arrow `A -.-> B` is not in Gitea yet. It comes from [ROADMAP.md](ROADMAP.md) or from the text of a Card. The list "Edges not in Gitea" below gives the source of each one.
A closed Card has no node, and its edges go.
Each open Card is a node. The Cards with no edge stand in the grid "Cards with no edge" at the bottom.
Each node shows the Card's column on the Conductor Board: "(Draft)", "(in Build)", "(in Review)", or "(no column)" for a Card that is on no column.
The fill shows the column too: grey for Draft, yellow for Build, green for Review, white for no column.
A node with a thick border waits on nothing open (layer 0): it can go into Build now.
The graph, layers and cycles come from a topological sort of the solid and the dotted arrows.
The design of this file: [conductor#73](http://127.0.0.1:3000/dendral/conductor/issues/73).

```mermaid
flowchart LR
  n13["#13 Remind the Engineer to update card, design doc and decision log (Draft)"]
  n49["#49 A failed check tries to pass; stop only for a person's decision (no column)"]
  n57["#57 Engineer works from the latest Card state (no column)"]
  n68["#68 TechLead restarts when its context fills (no column)"]
  n81["#81 Each AI session gets its context at each start (Draft)"]
  n121["#121 EngineerState Sensor: working, idle or asking from the hooks (Draft)"]
  n135["#135 Property tests for every law of the Core (no column)"]
  n136["#136 Fable run 1: this week's Stops ranked, each with a design fix (no column)"]
  n137["#137 Fable run 2: the law catalog of the Core (no column)"]
  n138["#138 Fable run 3: guide lines to delete (no column)"]
  n139["#139 Tonight's Fable runs leave three reviewed specifications (no column)"]
  dp738["Dendral-Platform#738 TechLead start loads the newest hand-off (no column)"]
  c9["C9 Lane view (no Card)"]
  after["After: check lists (no Card)"]

  n57 --> n49
  dp738 --> n81
  n121 -.-> n57
  n121 -.-> n68
  n121 -.-> n13
  n13 -.-> c9
  c9 -.-> after
  n137 -.-> n135
  n136 -.-> n139
  n137 -.-> n139
  n138 -.-> n139

  subgraph grid["Cards with no edge"]
    n46["#46 Landing page on port 4010 (no column)"]
    n51["#51 Decision records view (gated) (no column)"]
    n54["#54 Checks on the pull request; old words out (no column)"]
    n58["#58 End the Engineer when its Card is done (no column)"]
    n59["#59 Action log with reasons (no column)"]
    n70["#70 Risk Check ranks the Ready Cards (no column)"]
    n73["#73 Conductor redraws ROADMAP-GRAPH.md (no column)"]
    n75["#75 One module for every tmux call (Draft)"]
    n78["#78 Communication follows the style guide (Draft)"]
    n83["#83 Each Card shows its activity; a Delay alerts the Owner (Draft)"]
    n94["#94 TechLead reads the Punch list through the API; merge budget from history (Draft)"]
    n106["#106 Parallel Cards never pick the same decision number (in Review)"]
    n107["#107 Each Engineer runs as its own Linux user (Draft)"]
    n109["#109 A migration runs after the hand-over (in Review)"]
    n110["#110 The server log rotates at a fixed size (in Review)"]
    n114["#114 A new Erlang or Elixir version goes live with no restart by hand (no column)"]
    n115["#115 All settings from Conductor's own .env (Draft)"]
    n117["#117 Record each Engineer session's exit and token counts, even after a crash (Draft)"]
    n122["#122 Each Transition runs every CheckStep of card-lifecycle.md (Draft)"]
    n123["#123 Board Sensor: few Gitea calls; a Card off the Board leaves its column (Draft)"]
    n124["#124 Secret Scan verifies gitleaks; Credo checks; migrate check reads ENTRYPOINT (Draft)"]
    n126["#126 Tool policy closes the gaps of its first build (Draft)"]
    n127["#127 Every cassette passes the secret filter (Draft)"]
    n132["#132 The front door: one fixed address on port 4010 (Draft)"]
    n133["#133 A locked file matches only by its whole name (Draft)"]
    n134["#134 Card 40's hand-over scenario passes on every run (Draft)"]
    n140["#140 Gitea adapter tests pass on a slow or busy machine (no column)"]
    at35["app-template#35 A new app lists its settings in .env.example (Draft)"]
    aas6["alton-atland-site#6 A surprise last button on links.altonatland.com (in Build)"]
    n46 ~~~ n51 ~~~ n54 ~~~ n58 ~~~ n59 ~~~ n70 ~~~ n73 ~~~ n75
    n78 ~~~ n83 ~~~ n94 ~~~ n106 ~~~ n107 ~~~ n109 ~~~ n110 ~~~ n114
    n115 ~~~ n117 ~~~ n122 ~~~ n123 ~~~ n124 ~~~ n126 ~~~ n127 ~~~ n132
    n133 ~~~ n134 ~~~ n140 ~~~ at35 ~~~ aas6
  end

  classDef draft fill:#e5e5e5,color:#000
  classDef build fill:#fff2a8,color:#000
  classDef review fill:#c8f0c8,color:#000
  classDef nocolumn fill:#ffffff,color:#000
  classDef ready stroke-width:4px
  class n13,n81,n121,n75,n78,n83,n94,n107,n115,n117,n122,n123,n124,n126,n127,n132,n133,n134,at35 draft
  class aas6 build
  class n106,n109,n110 review
  class n49,n57,n68,n135,n136,n137,n138,n139,dp738,c9,after,n46,n51,n54,n58,n59,n70,n73,n114,n140 nocolumn
  class n121,n136,n137,n138,dp738,n46,n51,n54,n58,n59,n70,n73,n75,n78,n83,n94,n106,n107,n109,n110,n114,n115,n117,n122,n123,n124,n126,n127,n132,n133,n134,n140,at35,aas6 ready
```

## Edges not in Gitea

These dotted arrows have no Gitea issue dependency yet. The TechLead sets each one in Gitea, or the Owner removes it.

- #121 -.-> #57, #121 -.-> #68 and #121 -.-> #13: #121 is Card 8 of ROADMAP.md, the EngineerState Sensor. The graph of Wed 2026-12-02 drew Card 8 before #57 and #68, and the "Depends On" of #68 names Card 8. ROADMAP.md puts Card 8.1 (#13) after Card 8.
- #13 -.-> C9 -.-> After: the order of the path in ROADMAP.md.
- #137 -.-> #135: the text of #135 and #137. #135 builds its property tests from the law catalog of #137, after the Owner reviews it.
- #136, #137, #138 -.-> #139: #139 is the parent of the three Fable runs. It is done when the three runs are reviewed.

## Cards with no edge

These open Cards wait on nothing open and block nothing, so they stand in the grid at the bottom of the graph. Each one can go into Build now.

- #46 Landing page on port 4010 (no column)
- #51 Decision records view (gated) (no column)
- #54 Checks on the pull request; old words out (no column)
- #58 End the Engineer when its Card is done (no column)
- #59 Action log with reasons (no column)
- #70 Risk Check ranks the Ready Cards (no column)
- #73 Conductor redraws ROADMAP-GRAPH.md (no column)
- #75 One module for every tmux call (Draft)
- #78 Communication follows the style guide (Draft)
- #83 Each Card shows its activity; a Delay alerts the Owner (Draft)
- #94 TechLead reads the Punch list through the API; merge budget from history (Draft)
- #106 Parallel Cards never pick the same decision number (in Review)
- #107 Each Engineer runs as its own Linux user (Draft)
- #109 A migration runs after the hand-over (in Review)
- #110 The server log rotates at a fixed size (in Review)
- #114 A new Erlang or Elixir version goes live with no restart by hand (no column)
- #115 All settings from Conductor's own .env (Draft)
- #117 Record each Engineer session's exit and token counts, even after a crash (Draft)
- #122 Each Transition runs every CheckStep of card-lifecycle.md (Draft)
- #123 Board Sensor: few Gitea calls; a Card off the Board leaves its column (Draft)
- #124 Secret Scan verifies gitleaks; Credo checks; migrate check reads ENTRYPOINT (Draft)
- #126 Tool policy closes the gaps of its first build (Draft)
- #127 Every cassette passes the secret filter (Draft)
- #132 The front door: one fixed address on port 4010 (Draft)
- #133 A locked file matches only by its whole name (Draft)
- #134 Card 40's hand-over scenario passes on every run (Draft)
- #140 Gitea adapter tests pass on a slow or busy machine (no column)
- app-template#35 A new app lists its settings in .env.example (Draft)
- alton-atland-site#6 A surprise last button on links.altonatland.com (in Build)

## Cards of other repos

- app-template#35 is on the Conductor Board, in Draft. It has no edge.
- alton-atland-site#6 is on the Conductor Board, in Build. It has no edge.
- Dendral-Platform#738 is open. conductor#81 waits on it in Gitea.
- Dendral-Platform#741 is open, but it has no node: it waited only on conductor#55, which is closed, and it is not on the Conductor Board.
- Dendral-Platform#742 is open, but it has no node: it waited only on conductor#97, which is closed, and it is not on the Conductor Board.

## Layers

Layer 0 waits on nothing open. A node in layer k waits only on nodes in lower layers.

| Layer | Nodes |
|---|---|
| 0 | #46, #51 (gated), #54, #58, #59, #70, #73, #75, #78, #83, #94, #106, #107, #109, #110, #114, #115, #117, #121, #122, #123, #124, #126, #127, #132, #133, #134, #136, #137, #138, #140, app-template#35, alton-atland-site#6, Dendral-Platform#738 |
| 1 | #13, #57, #68, #81, #135, #139 |
| 2 | #49, C9 |
| 3 | After |

## Cycles

The graph has no cycle.

## Longest chain

#121 → #13 → C9 → After (four steps). All its arrows are dotted.
#121 → #57 → #49 is next (three steps). Only its last arrow is in Gitea.
#137 → #135 and Dendral-Platform#738 → #81 have two steps each.

## Steps with no Card

These steps of [ROADMAP.md](ROADMAP.md) have no Card yet. C9 and After are nodes in the graph, with the edges that ROADMAP.md gives.

- C9: the lane view. It comes after Card 8.1 (#13).
- After: the check lists per type label. It comes after C9.
- RollBack and the label scope names: ROADMAP.md gives these steps no edge to an open Card, so the graph does not show them.
- C8 has a Card now: #121.
