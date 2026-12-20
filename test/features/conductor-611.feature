Feature: Every page and every Query of Conductor keeps a speed budget with no edit per Card
  As the Owner
  So that I never fly blind on speed, and no Card makes Conductor slow without a red check or a red measure
  I want each check to list its targets from the code itself, so that a new page or Query falls under it at once

  Scenario: A Query that does too much work fails CI
    Given the stand-in StateKeeper holds the data of 1,000 Card runs
    And a pull request makes one Query read every Stop twice
    When CI runs the work budget test
    Then the test fails and names the Query and its count of reductions

  Scenario: A new Query falls under the budget with no edit
    Given an Engineer adds a Query module under the Queries folder
    When CI runs the work budget test
    Then the test measures the new Query with the default budget

  Scenario: A new page falls under the budget with no edit
    Given an Engineer adds a live route to the router
    When CI runs the work budget test
    Then the test measures the background load of the new page

  Scenario: The Owner reads the page load time in the tray
    Given Conductor loaded the Progress page 40 times between 9:00 and 10:00 today
    And 36 of those loads took less than 1.5 seconds
    When the Owner opens the Progress page at 10:05
    Then "Page load (p90)" shows 1.5 s at 9 AM, on its goal of under 2 s

  Scenario: An hour with no page load is not measured
    Given Conductor loaded no page between 2:00 and 3:00 today
    When the Owner opens the Progress page
    Then "Page load (p90)" shows no point at 2 AM, not 0
