Feature: A withdrawn approval stays withdrawn
  As the Owner
  So that no Irreversible change merges without my yes
  I want my move to Draft to end each approval for good

  Scenario: A restart keeps a withdrawn approval withdrawn
    Given the Owner granted the merge of the Irreversible Card A, and then moved it back to Draft
    And its Engineer ended, and Conductor restarted
    When the Owner moves Card A into Build again
    Then Card A waits for a new grant of its merge

  Scenario: The move to Draft happens while Conductor is down
    Given the Owner granted the merge of the Irreversible Card A
    And the Owner moved Card A to Draft and into Build again while no copy of Conductor ran
    When Conductor starts
    Then Card A waits for a new grant of its merge, or its moves on Gitea prove the order

  Scenario: An approval with no move to Draft survives a restart
    Given the Owner granted the merge of the Irreversible Card B in Build
    When Conductor restarts
    Then the grant of Card B still counts
