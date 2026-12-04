Feature: A merged pull request ends its Card
  As the Owner
  So that the board never shows a finished Card as work in progress
  I want each Card whose pull request merged to be in Done, and each Card that waits to have a Stop

  Scenario: The Owner merges a pull request in Build with no CI result
    Given a Card in Build whose Engineer runs and whose CI has no result
    When the Owner merges the Card's pull request
    Then Conductor moves the Card to Done within 2 minutes
    And Conductor ends the Card's Engineer

  Scenario: The Owner merges a pull request with red CI in Review
    Given a Card in Review whose CI is red
    When the Owner merges the Card's pull request
    Then Conductor moves the Card to Done
    And Conductor sends the Engineer no red-CI message

  Scenario: A closed Card whose session runs gets a Stop
    Given a closed Card that is not in Done, whose Engineer has no hooks and still runs
    When the Clock ticks
    Then the Card has an open Stop with the Cause "session-not-ended"

  Scenario: A merged Card reaches Done after a restart
    Given a saved Card in Build whose pull request merged while Conductor was down
    When Conductor starts
    Then Conductor moves the Card to Done
