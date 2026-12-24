Feature: The start command tells the truth
  As a new user
  So that I know that Conductor works
  I want "conductor start" to wait for the result of the start

  Scenario: A new user starts Conductor
    Given no copy of Conductor runs
    When the user types "conductor start"
    Then the command waits until a copy holds the Lock, for at most 2 minutes
    And it prints the copy that works and exits with 0

  Scenario: The copy crashes at boot
    Given a copy that ends before it holds the Lock
    When the user types "conductor start"
    Then the command exits with an error
    And it prints the last lines of the server log

  Scenario: Conductor works already
    Given a copy holds the Lock
    When the user types "conductor start"
    Then the command prints the copy that works with no wait
