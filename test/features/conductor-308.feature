Feature: A merge refused because master moved updates the branch
  As the Owner
  So that two merges at the same second never leave a Card to wait for hours
  I want a refused merge of a branch behind the new master to update the branch

  Scenario: Master moves during the merge
    Given the pull request of a Card is current with master when Conductor reads it
    And another merge moves master before Conductor's merge
    When Gitea refuses Conductor's merge
    Then Conductor updates the Card's branch from master
    And the merge job is completed

  Scenario: Another refusal stays an error
    Given the pull request of a Card is current with master
    When Gitea refuses the merge for another reason
    Then the merge job fails with the refusal of Gitea
