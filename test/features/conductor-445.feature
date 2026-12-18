Feature: The racy tests wait for their child process
  As the Owner
  So that the suite passes or fails on the code, not on the speed of the runner
  I want the review timeout test, the old-session test and the start text test to wait for their child process

  Scenario: The stand-in reviewer ignores TERM before TERM comes
    Given a runner that needs 3 s to start the stand-in reviewer
    When the review timeout test runs
    Then KILL ends the call after the grace time
    And the test passes

  Scenario: The old-session test reads a live process number
    Given a child process that exits only after the test has read its number
    When the old-session test runs
    Then it reads the number and the child exits 0
    And the test passes

  Scenario: The start text test waits for a slow API
    Given an API that answers the SessionStart hook after 4 s
    When the start text test of conductor#310 runs
    Then the hook prints the start text
    And the test passes
