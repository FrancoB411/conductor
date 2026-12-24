Feature: The milestones load, then show by themselves
  As the Owner
  So that a Deploy never makes my project look empty
  I want the two milestone panels to say that they load until the first read

  Scenario: The Owner opens the page before the first read
    Given Conductor started, and it has not read the milestones yet
    When the Owner opens the Progress page
    Then the panels "Milestones" and "Shipped" say "Loading"
    And no panel says "No open milestone." or "No shipped milestone."

  Scenario: The first read comes while the page is open
    Given the page is open and the two panels say "Loading"
    When Conductor reads the milestones
    Then the two panels show them with no reload

  Scenario: The project has no open milestone
    Given Conductor read the milestones, and none is open
    When the Owner opens the Progress page
    Then the panel "Milestones" says "No open milestone."

  Scenario: The config names no roadmap
    Given a Conductor whose config names no roadmap, so it never reads milestones
    When the Owner opens the Progress page
    Then the panel "Milestones" says "No open milestone.", and does not load with no end
