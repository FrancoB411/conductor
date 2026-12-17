Feature: Each state of a Card names who it waits on
  As the Owner
  So that each Stop that I see names a real wait
  I want each Card state to name its waiter, with "Conductor acts" and "the Engineer waits on its own background job"

  Scenario: Conductor acts after a failed code review
    Given a Card in Review whose code review failed
    When Conductor moves the Card back to Build and gives its Engineer a Fresh Start
    Then the Card shows "Conductor acts" with the Command fresh_start
    And the Card gets no no-reason Stop

  Scenario: The Engineer waits on its own background test run
    Given an Engineer starts its tests with run_in_background true
    When the Engineer ends its turn while the tests run
    Then the Card shows that the Engineer waits on its background job
    And the Card gets no owner-decision Stop and no no-reason Stop

  Scenario: A new Stop never starts before the open Stop ends
    Given a Card with an open ci-running Stop that began at 09:12:26
    When the Card's state changes at 09:20:05 and the last hook came at 09:12:22
    Then the new Stop begins at 09:20:05 or later

  Scenario: The TechLead's answer ends a refusal
    Given a Card with an open guard-refused Stop
    When the TechLead answers the Engineer, and the Engineer ends its turn before the next Clock Fact
    Then the guard-refused Stop ends at the first Clock Fact after the answer

  Scenario: The status pill reads "Conductor acts" as data
    Given Conductor runs the Command merge_pull_request on a Card
    When the Progress page reads the lanes
    Then the lane of the Card holds the field acting with the Command and its start

  Scenario: The status pill shows the transition
    Given a Card in Build
    When Conductor runs a Command that moves the Card
    Then the status pill of the Card folds to a dot that pulses in the accent colour
    And the pill stays a dot until the new state arrives
    And then the pill extends with the label and the colour of the new state
