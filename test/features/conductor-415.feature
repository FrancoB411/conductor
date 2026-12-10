Feature: mix precommit holds the changed-line gate of CI
  As an Engineer
  So that a passing mix precommit predicts a green CI
  I want mix precommit to fail on a changed line that no test runs, as CI does

  Scenario: A changed line with no test fails precommit
    Given a branch that adds a line of lib/ that no test runs
    When the Engineer runs mix precommit
    Then precommit fails, and its output names the file and the line

  Scenario: A covered change passes
    Given a branch whose changed lines of lib/ each run in a test
    When the Engineer runs mix precommit
    Then the changed-line step passes

  Scenario: CI and precommit agree
    Given the same commit
    When CI and mix precommit run the changed-line step
    Then both run the same diff-cover command with --fail-under=100, and both give the same result
