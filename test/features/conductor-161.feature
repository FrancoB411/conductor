Feature: A roadmap redraw never moves master
  As the Owner
  So that each Card's pull request stays current with master unless real work merged
  I want Conductor to write the roadmap graph on its own branch

  Scenario: A redraw writes the graph on its branch and master does not move
    Given an open Card pull request that is current with master
    When a dependency of an open Card changes and Conductor redraws the graph
    Then ROADMAP-GRAPH.md on the roadmap-graph branch holds the new graph
    And master has no new commit, and the pull request is still current with master

  Scenario: A redraw opens no pull request
    Given the dependencies of the open Cards change three times
    When Conductor redraws the graph each time
    Then Conductor opens no pull request for the graph

  Scenario: The first redraw makes the branch
    Given no roadmap-graph branch
    When Conductor redraws the graph
    Then Conductor makes the branch from master and writes the file on it
