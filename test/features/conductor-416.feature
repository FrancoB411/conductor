Feature: CI runs its parts at the same time
  As an Engineer
  So that each Card waits on CI for its slowest job, not for all its checks in a row
  I want the static checks, the browser tests and the test suite to run in their own jobs at the same time

  Scenario: The parts run in parallel
    Given a pull request that changes code
    When CI runs
    Then the static checks, the browser tests and the test suite each run in their own job, at the same time

  Scenario: One required check stays
    Given the jobs of CI
    When one of them fails
    Then the job named test fails, and Conductor reads the same required check as before

  Scenario: CI is faster
    Given the same commit
    When CI runs before and after this Card
    Then the PR gives both wall times from push to the result of the job named test, and the new one is shorter
