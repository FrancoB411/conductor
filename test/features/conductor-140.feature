Feature: The Gitea adapter tests pass the same way on a slow or busy machine
  As the Owner
  So that a red CI always means a real bug
  I want no Gitea adapter test to depend on how fast the machine answers

  Scenario: The Gitea adapter tests run on a busy machine
    Given the Gitea adapter tests in test/conductor/adapters/git_host/
    When they run 50 times with random seeds while the CPU is busy
    Then each run passes
    And no test config sets a receive_timeout for all Gitea calls
