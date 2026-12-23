Feature: One bad job hides nothing else
  As the Owner
  So that the work goes on when one part of CI fails
  I want Conductor to read each Card and each failed job on its own

  Scenario: Gitea cannot give the log of a failed job
    Given Card A has a red CI, and Gitea answers 404 for the log of its failed job
    When the Board Sensor reads the Board
    Then the StateKeeper gets the Facts of every other Card
    And Card A waits on its Engineer with the Cause ci-failed

  Scenario: The log comes later
    Given Gitea gave no log for a failed job in the last pass
    When Gitea gives the log in a later pass
    Then the Fact of Card A holds the log

  Scenario: A test fails after the job with the Owner step
    Given a job of the newest commit failed with an "OWNER STEP:" line
    When a test job of the same commit fails later
    Then Conductor tells the Engineer of the failed test
