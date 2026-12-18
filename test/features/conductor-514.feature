Feature: Conductor shows whether a merged Card works in production
  As the Owner
  So that Done means the change works live, not only that it merged
  I want each merged Card to show whether its smoke tests pass in production

  Scenario: The smoke tests pass
    Given a merged Card whose merge commit has a green smoke status on master
    When Conductor runs the Check Shipped
    Then the Check passes and the Card shows Shipped

  Scenario: The smoke tests fail
    Given a merged Card whose merge commit has a red smoke status on master
    When Conductor runs the Check Shipped
    Then Conductor posts a warning on the Card that names the failed job, and the Card still moves to Done

  Scenario: The smoke tests have not run yet
    Given a merged Card whose merge commit has a pending smoke status, or none
    When Conductor runs the Check Shipped
    Then the Card shows the Lane pill "Deploying", and the Owner can run the Check again with run_check_again

  Scenario: A Card with no smoke line
    Given a merged Card whose Definition of Done has no "Test: smoke" line
    When Conductor runs the Check Shipped
    Then the Check passes at once
