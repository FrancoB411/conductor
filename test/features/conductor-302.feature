Feature: The roadmap graph shows the open Cards of the milestone
  As the Owner
  So that I see what is left before Conductor reaches feature parity
  I want the graph to draw only the open Cards of the Feature parity milestone

  Scenario: A Card outside the milestone has no node
    Given an open Card of the conductor repo with no milestone
    When Conductor redraws the roadmap graph
    Then the graph has no node for it
