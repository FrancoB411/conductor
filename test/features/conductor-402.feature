# The scenarios of dendral/conductor#402, run by conductor_402_test.exs.
Feature: The GitHub publish is no required check of a pull request
  As the Owner
  So that each pull request reaches Review and merges, and each commit is scanned before it goes public
  I want the GitHub publish to run in its own push-to-master workflow

  Scenario: A pull request runs CI
    Given the CI files at the head of a pull request
    When Conductor reads the required checks
    Then the list does not hold a publish-github check
    And the pull request can pass RequiredChecksReported

  Scenario: A push to master
    Given a new commit on master
    When CI runs
    Then the history scan runs on the full history first
    And only when it passes, the publish job pushes master to GitHub
