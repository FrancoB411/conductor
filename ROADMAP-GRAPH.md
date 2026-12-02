Drawn by hand on Wed 2026-12-02 from the Gitea dependencies, until conductor#73 draws it.

# Roadmap Graph

An arrow `A --> B` means B waits on A.
The Card edges are Gitea issue dependencies.
The steps with no Card (6b, C7, C8, C9, After) come from [ROADMAP.md](ROADMAP.md).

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
  n55["#55 Session start reading order"]
  n57["#57 Engineer works from the latest Card state"]
  n58["#58 End the Engineer when its Card is done"]
  n59["#59 Action log with reasons"]
  n63["#63 Stateful Gitea twin in tests"]
  n64["#64 CommandPicker laws with Lynx"]
  n66["#66 Tell the Engineer once on red CI (in progress)"]
  n68["#68 TechLead restarts when its context fills"]
  n70["#70 Risk Check ranks the Ready Cards"]
  n71["#71 Fingerprinter re-runs Checks on Fact change"]
  n72["#72 Tool policy with refusals and grants"]
  n73["#73 Conductor redraws ROADMAP-GRAPH.md"]
  s6b["6b Automatic merge (no Card)"]
  c7["C7 API with the Authenticator (no Card)"]
  c8["C8 EngineerState Sensor (no Card)"]
  c9["C9 Lane view (no Card)"]
  after["After: check lists (no Card)"]

  n46 --> n52
  n72 --> n13
  n66 --> n13
  n72 --> n57
  n53 --> n57
  n66 --> n57
  n57 --> n49
  n53 --> n49
  n71 --> n70
  n40 --> n73
  n71 --> n73
  n63 --> s6b
  n64 --> s6b
  n71 --> s6b
  c7 --> c8
  c7 --> n72
  c7 --> n68
  c8 --> n68
  c8 --> c9
  n71 --> after
  s6b --> after
  s6b --> n58
  c8 --> n57
  s6b --> n73
```

## Layers

Layer 0 can start now. A node in layer k waits only on nodes in lower layers.

| Layer | Nodes |
|---|---|
| 0 | #40, #46, #51 (gated), #53, #54, #55, #59, #63, #64, #66 (in progress), #71, C7 |
| 1 | #52, #70, #72, 6b, C8 |
| 2 | #13, #57, #58, #68, #73, C9, After |
| 3 | #49 |

## Longest chain

C7 → C8 → #57 → #49 (four steps).
C7 → #72 → #57 → #49 is as long.
The graph has no cycle.
