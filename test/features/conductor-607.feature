# The scenarios of dendral/conductor#607, run by conductor_607_test.exs.
Feature: The tests teach each Gitea rule to one stand-in
  As the Owner
  So that each Card teaches each Gitea rule once, and Engineers stop editing tests that their Card does not touch
  I want the old test GitHost to take no new rule, and each moved test to use the Gitea twin

  Scenario: A pull request adds a rule to the old test GitHost
    Given an Engineer adds a function to test/support/adapters/git_host/fake.ex
    When CI checks the pull request
    Then CI fails the pull request
    And the message names the Gitea twin as the place for the rule

  Scenario: A pull request deletes lines of the old test GitHost
    Given an Engineer deletes a function of fake.ex that no test calls
    When CI checks the pull request
    Then CI passes that check

  Scenario: A failed read of the changed files keeps every job required
    Given the Gitea twin answers 500 to the read of the changed files of a pull request
    When the StateKeeper walks the Card
    Then RequiredChecksReported keeps every job of the pull request required
