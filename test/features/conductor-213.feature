Feature: The TechLead learns of a failed Deploy
  As the TechLead
  So that a failed Deploy becomes a bug Card at once
  I want one message for each failed Deploy

  Scenario: The smoke test fails
    Given a new commit on master
    When its Deploy fails at the smoke test
    Then the TechLead's to-do list holds one item with the commit, the step and the log tail

  Scenario: The same commit gives one message
    Given a commit in deploy-failed
    When the working copy reads master again at that commit
    Then no second item shows
