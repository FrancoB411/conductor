Feature: Oban tries a failed branch update again
  As the TechLead
  So that one part of Conductor retries a failed Command
  I want ObanUniqueJob, not the Gitea Adapter, to send a failed branch update again

  Scenario: Gitea answers 500 while the branch lacks master
    Given a Card whose branch lacks the newest master
    When Gitea answers 500 to its update_branch
    Then the job fails at once, and Oban tries it again 5 minutes later

  Scenario: Gitea answers 500 while the branch holds master
    Given a Card whose branch already holds the newest master
    When Gitea answers 500 to its update_branch
    Then the update is done, and Oban tries nothing again

  Scenario: Gitea answers 409
    Given a Card whose branch conflicts with master
    When Gitea answers 409 to its update_branch
    Then the Engineer gets one line that names the conflict
