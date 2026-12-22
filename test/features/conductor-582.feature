Feature: The Progress page draws today's Performance as hourly charts
  As the Owner
  So that I see at a glance which hour of today was slow or unreliable
  I want each measure as a chart of today's hours, and a count of today's merges

  Scenario: The tray shows two sections
    Given the StateKeeper holds today's nine measures
    When the Owner opens the Progress page
    Then the tray shows the section Speed with six measures and the section Reliability with three

  Scenario: Each chart shows the state of each hour
    Given "Build to merge" is on goal from 12 AM to 1 PM, off goal from 1 PM to 3 PM, and on goal after
    When the Owner opens the Progress page at 4 PM
    Then the line of "Build to merge" is green to 1 PM, amber from 1 PM to 3 PM, and green after
    And a faint amber shade stands behind 1 PM to 3 PM, over the grey normal band
    And the axis shows 12 AM, 6 AM, 12 PM and "now"
    And the end dot has the color of the state of now

  Scenario: An hour far off goal shows red
    Given "Minutes per CI round" shows 11 min at 2 PM
    When the Owner opens the Progress page
    Then the line of "Minutes per CI round" is red at 2 PM

  @e2e
  Scenario: The charts draw in from the left
    Given the StateKeeper holds today's hourly points
    When the Owner opens the Progress page
    Then one clip edge shows each line and its hour ticks from left to right, in 900 ms
    And no part of the right side shows before the edge
    And the band, the shades and the labels fade in

  @e2e
  Scenario: The merged-today count rolls up at a merge
    Given the top of the Progress page shows "Merged today 27"
    When Gitea merges a Card's pull request, and the Measures Sensor reads it
    Then the count rolls up to 28, digit by digit
    And the count equals the sum of the hours of "Cards merged per hour"

  @e2e
  Scenario: Reduced motion draws the charts at once
    Given the browser asks for reduced motion
    When the Owner opens the Progress page
    Then each chart shows whole at once, and the count changes with no roll
