Feature: No CI job only repeats the result of others
  As the Owner
  So that a finished change merges at once
  I want CI to run only jobs that check something

  Scenario: The last real job ends
    Given a pull request whose real CI jobs all passed
    When the last of them ends
    Then Conductor sees CI as green with no other job

  Scenario: One real job fails
    Given a pull request where only the job "laws" failed
    When its CI ends
    Then Conductor sees CI as red
    And the Engineer reads the name "laws"

  Scenario: A job never starts
    Given a pull request whose job "suite" gave no status
    When every other job passed
    Then Conductor still waits for "suite"
