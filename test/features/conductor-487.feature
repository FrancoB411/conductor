Feature: The Progress page drops the Burn-down tray
  As the Owner
  So that the page shows no tray of a finished project
  I want the Progress page without the Burn-down tray

  Scenario: The Owner opens the Progress page
    Given two open milestones with Cards, some closed
    When the Owner opens /progress
    Then the page shows the Owner's to-do list, the TechLead's to-do list, the Engineers panel, the Milestones panel and the Performance measures
    And the page shows no Burn-down tray and no row of a day

  Scenario: A new day comes
    Given a Dependencies Fact and a Clock Fact of a new day in the Owner's time zone
    When the StateKeeper takes the Clock Fact
    Then the StateKeeper writes no row of a daily count

  Scenario: Conductor redraws the roadmap graph
    Given the milestone holds 45 Cards, 37 closed
    When Conductor redraws ROADMAP-GRAPH.md
    Then the file starts with the comment "Conductor draws this file", not with a count line
