Feature: Each Transition runs every Check of its design
  As the Owner
  So that a Card moves only when the design says it may
  I want each Transition to run the Checks of card-lifecycle.md

  Scenario: A Card with an open blocker stays in Draft
    Given a Card in Draft that names an open blocker
    When the Owner moves it into Build
    Then the DraftToBuild Transition fails on NoBlockers

  Scenario: Each Transition lists the Checks of its table
    Given the tables of card-lifecycle.md
    When the Engineer reads the Checks of each Transition
    Then each Transition lists the Checks of its table, in their order
