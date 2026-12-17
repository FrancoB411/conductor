Feature: Each Card shows what it is doing, and each Delay alerts the Owner
  As the Owner
  So that I know what each Card is doing at any time, and I see only what needs me
  I want each Card to show what it is doing and for how long, and each Delay to alert me

  Scenario: The Card shows what it is doing and for how long
    Given a Card with an open "ci-running" Stop that began 5 minutes ago
    When the Owner opens the Progress page
    Then the Card shows "waiting on CI" and its 5 minutes in that state, and the Card on the Board has no label

  Scenario: A Stop that passes its time budget becomes one Delay
    Given a Card with an open "owner-decision" Stop
    When the Stop passes its 30-minute time budget
    Then Conductor saves the Delay and sends the Owner one alert with the Cause and the start
    And the next Clock Fact adds no second Delay for that Card

  Scenario: A short Stop never alerts the Owner
    Given an "owner-decision" Stop that ends after 30 seconds
    Then the Owner gets no alert, and the Card no label and no comment

  Scenario: A Wait under its budget is on the TechLead's list only
    Given a Card with an open "ci-failed" Stop under its budget
    When the TechLead runs the to-do Query
    Then the list shows the Card and its time left, and the Owner's list does not show it

  Scenario: A Delay saved before a crash survives it
    Given a Delay saved before Conductor stops
    When Conductor starts again and the Stop ends
    Then the Delay leaves the Owner's to-do list

  Scenario: The Building label leaves a Card when its Engineer stops
    Given a Card in Done with the label "Building" whose Engineer runs
    When Conductor ends the Engineer
    Then the Card no longer has the label "Building"
