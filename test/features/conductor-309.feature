Feature: A Command that fails 3 times stops and reports a Delay
  As the Owner
  So that no Card waits hours on a Command that keeps failing
  I want Conductor to stop a Command after 3 tries and tell me

  Scenario: The third failure stops the Command
    Given a Command of a Card failed 2 times
    When the Command fails a third time
    Then Oban runs the Command no more

  Scenario: A stopped Command keeps its Stop
    Given a Command of a Card failed 3 times
    When the Clock ticks
    Then the Card has an open conductor-error Stop that says Oban runs the Command no more

  Scenario: The stopped Command becomes a Delay
    Given a Card has a conductor-error Stop for a Command that failed 3 times
    When the Stop passes its Time budget
    Then the TechLead's to-do list holds the Delay with the Command and its last error, and no Delay email goes to the Owner

  Scenario: A newer run of the Command ends the Stop
    Given a Command of a Card failed 3 times
    When a newer job of the same Command of the Card completes
    Then the conductor-error Stop of the Card ends
