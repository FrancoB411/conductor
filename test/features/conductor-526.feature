Feature: Commands take the Card text and the Epic from the Facts
  As the Owner
  So that an Engineer works from the Card text that the Checks passed
  I want each Command to use the values that the Sensors read, and no Command to read Gitea again

  Scenario: Conductor starts an Engineer
    Given a Card in Build of an Epic, whose Card and Epic Facts the GitHost Sensor read
    When ObanUniqueJob runs StartEngineer
    Then the first prompt lists the Enforced Rules and the Epic's Feature of the Facts, and the Command reads no Card and no milestone from Gitea

  Scenario: CI ends red on a commit
    Given an Engineer whose pull request has a red commit
    When ObanUniqueJob runs TellEngineer
    Then the prompt names the red commit and the tool ci_log, and the Command reads no status from Gitea

  Scenario: Conductor reviews a commit
    Given a Card in Review
    When ObanUniqueJob runs ReviewCode
    Then the review reads the Card text of the job, not a new read of the Card
