Feature: The Milestones panel shows each milestone's dependency graph in priority order
  As the Owner
  So that I always know which milestone comes next and which Card holds up the most work
  I want each milestone in priority order, with the dependency graph of all its Cards

  Scenario: The Owner sees the milestones in priority order
    Given three milestones, and a Card of the second milestone waits on a Card of the third
    When the Owner opens the Progress page
    Then the Milestones panel shows the third milestone before the second, each drawer closed
    And each row shows its order number, its full name, its bar and its done/total count

  Scenario: The Owner opens a milestone and sees its hotspot
    Given a milestone whose Card waits on a Card of another milestone, and a Card that two Cards wait on
    When the Owner opens the drawer of that milestone
    Then the graph shows every Card of the milestone from every repo, and ends in one milestone node
    And the Card of the other milestone has a dashed border and the label "Milestone N"
    And the Card that two Cards wait on says "2 Cards wait on it"

  Scenario: The Owner goes from an Engineer Card to its milestone
    Given an Engineer works on a Card of milestone 2
    When the Owner presses the link "Milestone 2: <name> ›" under the Engineer Card
    Then the page scrolls to the drawer of milestone 2, opens it, and outlines that Card as picked

  @e2e
  Scenario: The Owner reads a graph on a phone
    Given a milestone with 8 Cards in one layer
    When the Owner opens its drawer at 390 px wide
    Then each Card fills one row, the page does not scroll sideways, and the drawer has no inner scroll box

  Scenario: The Owner reviews each part in the Storybook
    Given the new and the changed parts of the page
    When the Owner opens their story pages
    Then each part shows each data case and each state that this Card names
