Feature: An Engineer reads why CI failed with a Conductor tool
  As the Owner
  So that a Card with red CI never waits on the TechLead to read a log by hand
  I want each Engineer to read the failed lines of its own red CI with the tool ci_log

  Scenario: The Engineer reads the failed lines of its red CI
    Given a Card whose newest commit has a failed CI job with a 4 MB log
    When the Engineer of the Card calls ci_log with its Card
    Then the answer names each failed job and holds its result line, each failure block and its last 50 lines
    And the answer is 40,000 characters or less

  Scenario: An Engineer reads only its own Card
    Given the Engineers of two Cards
    When the Engineer of the first Card calls ci_log with the second Card
    Then the Authorizer refuses it

  Scenario: A green CI has no failed lines
    Given a Card whose newest commit has green CI
    When the Engineer calls ci_log
    Then the answer says that CI passed on that commit

  Scenario: The CI-red prompt names the tool
    Given a Card whose CI ends red
    When Conductor tells the Engineer
    Then the prompt says to call ci_log, and does not say to open the log
