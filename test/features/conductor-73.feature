Feature: Conductor redraws the roadmap graph from the dependencies
  As the Owner
  So that the roadmap order always follows the dependencies between Cards
  I want Conductor to compute the graph from the GitHost dependencies and write it to ROADMAP-GRAPH.md

  Scenario: A new dependency redraws the graph
    Given Card A has no dependency
    When the Owner makes Card A depend on Card B
    Then ROADMAP-GRAPH.md on the roadmap-graph branch shows an arrow from B to A, and A one layer after B

  Scenario: A merge redraws the graph
    Given Card A depends on Card B
    When Card B merges and closes
    Then the graph has no node for B, and A moves up one layer

  Scenario: No change, no write
    Given the dependencies did not change since the last graph
    When the reconcile runs
    Then Conductor writes nothing

  Scenario: A cycle is named
    Given Card A depends on Card B and Card B depends on Card A
    When Conductor computes the graph
    Then ROADMAP-GRAPH.md names the cycle and both Cards
