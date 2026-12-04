Feature: Each Card shows what it is doing, and each Delay alerts the Owner
  As the Owner
  So that I know what each Card is doing at any time, and I see only what needs me
  I want each Card to show what it is doing and for how long, and each Delay to alert me

  Scenario: The Card shows what it is doing and for how long
    Given a Card with an open "ci-running" Stop that began 5 minutes ago
    When the Owner opens the Card on the Board
    Then the Card has the label "Now: waiting on CI", and its timeline shows when it was added

  Scenario: A Stop that passes its time budget becomes one Delay
    Given a Card with an open "no-reason" Stop
    When the Stop passes its 10-minute time budget
    Then Conductor saves the Delay, adds the "Delay" label and writes one comment with the Cause and the start
    And the next Clock Fact adds no second Delay for that Card

  Scenario: A short Stop never alerts the Owner
    Given a "no-reason" Stop that ends after 30 seconds
    Then the Card gets no "Delay" label and no comment

  Scenario: A Wait under its budget is on the TechLead's list only
    Given a Card with an open "ci-failed" Stop under its budget
    When the TechLead runs the to-do Query
    Then the list shows the Card and its time left, and the Owner's list does not show it

  Scenario: A Delay saved before a crash survives it
    Given a Delay saved before Conductor stops
    When Conductor starts again and the Stop ends
    Then the "Delay" label leaves the Card

  Scenario: The Building label leaves a Card when its Engineer stops
    Given a Card in Done with the label "Building" whose Engineer runs
    When Conductor ends the Engineer
    Then the Card no longer has the label "Building"
