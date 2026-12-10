Feature: CI uses the cached Hex packages
  As an Engineer
  So that a network fault at hex.pm never fails the CI of a Card
  I want each CI job to fetch the deps only when the cache does not hold the deps of the exact mix.lock

  Scenario: An unchanged mix.lock needs no network
    Given the cache holds the deps of the mix.lock of the pull request
    And repo.hex.pm refuses each connection
    When CI runs the jobs test and laws
    Then the step "mix deps.get" is skipped in each job
    And each job passes

  Scenario: A changed mix.lock fetches with retries
    Given the pull request changes mix.lock
    And repo.hex.pm refuses the first connection and accepts the second
    When CI runs the job test
    Then "mix deps.get" runs a second time after 15 seconds
    And the job passes
