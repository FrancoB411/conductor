Feature: Milestone bars at full width
  As the Owner
  So that I compare the progress of milestones at a glance
  I want each milestone bar under its name, at full width, at the same x on every row

  Scenario: The Milestones panel
    Given the Progress page shows three open milestones
    When the Owner reads the Milestones panel
    Then each row shows the name on the left and the count on the right on line 1
    And each row shows its bar on line 2, from the start of the name to the right edge
    And every bar starts and ends at the same x

  Scenario: The Shipped panel
    Given a milestone that shipped
    When the Owner reads the Shipped panel
    Then line 1 shows the name, the count and the close date
    And line 2 shows the bar at full width

  Scenario: Phone width
    Given a screen 390 px wide
    When the Owner opens the Progress page
    Then each row keeps the same two lines
