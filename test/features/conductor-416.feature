Feature: CI runs its parts at the same time
  As an Engineer
  So that each Card waits on CI for its slowest job, not for all its checks in a row
  I want the static checks, the browser tests and the test suite to run in their own jobs at the same time

  Scenario: The parts run in parallel
    Given a pull request that changes code
    When CI runs
    Then the static checks, the browser tests and the test suite each run in their own job, at the same time
