Feature: Each Progress chart explains itself
  As the Owner
  So that I can tell at a glance whether a chart is good or bad, and why
  I want an info pop-up on each chart with its meaning, its goal, its normal range and its common causes

  Scenario: The Owner opens the info of a chart
    Given the Progress page shows "Minutes per CI round" at 20 min
    When the Owner clicks the info icon of that chart
    Then a pop-up names what the chart counts, the goal 7 min and the normal range 2 to 6 minutes
    And it marks the current value 20 min as off the scale, in red

  @e2e
  Scenario: A chart near the bottom of the window opens upward
    Given the chart "Owner messages per Card" sits at the bottom of the window
    When the Owner clicks its info icon
    Then the pop-up opens above the icon, and no part of it is outside the window

  @e2e
  Scenario: A click outside closes the pop-up
    Given the info pop-up of "Build to merge" is open
    When the Owner clicks anywhere outside it
    Then the pop-up closes

  Scenario: A chart with weak data warns the Owner
    Given the chart "Change failure rate" has a caveat
    When the Owner opens its info
    Then a yellow box says that a merge of today can still fail, because the nightly run tests master once a day

  @e2e
  Scenario: The phone shows a drawer that fits its content
    Given a screen 390 px wide
    When the Owner taps the info icon of "Page load (p90)"
    Then a drawer opens from the bottom, no taller than its content
    And a tap outside it closes it
