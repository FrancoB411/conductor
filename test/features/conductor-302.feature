Feature: The roadmap graph is the burn-down to feature parity
  As the Owner
  So that I see what is left before Conductor reaches feature parity
  I want the graph to draw only the open Cards of the Feature parity milestone, with its count

  Scenario: A Card outside the milestone has no node
    Given an open Card of the conductor repo with no milestone
    When Conductor redraws the roadmap graph
    Then the graph has no node for it

  Scenario: The graph counts the milestone
    Given the milestone holds 45 Cards, 37 closed
    When Conductor redraws the roadmap graph
    Then its first line says "Feature parity: 37 of 45 closed, 8 open."

  Scenario: A merge redraws the count
    Given the graph says 8 open
    When a Card of the milestone closes
    Then the graph says 7 open
