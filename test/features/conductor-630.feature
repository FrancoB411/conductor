Feature: The code review runs right after the first green CI
  As the Owner
  So that a failed review never costs a merge-queue turn and a second CI run
  I want Conductor to review a Card as soon as CI turns green on its newest commit

  Scenario: A green Card behind master gets its review before its branch update
    Given CI passed on the newest commit of a Card's pull request
    And the branch lacks a commit of master
    And no code review of that commit exists
    When Conductor walks the Card
    Then Conductor runs the code review of that commit
    And Conductor does not update the branch

  Scenario: A failed review sends the Card back to its Engineer before any branch update
    Given CI passed on the newest commit, and the branch lacks a commit of master
    And the code review of that commit failed with fix tries left
    When Conductor walks the Card
    Then the Card shows in Build, and its Engineer gets a Fresh Start that names the review comment
    And Conductor does not update the branch

  Scenario: A passed review carries over the branch update
    Given the code review passed the newest commit of a Card
    And Conductor updated the branch with master in the Card's merge-queue turn
    When CI passes on the update commit
    Then Conductor merges the pull request with no second review

  Scenario: No review runs while a fixed shortcut tag stays
    Given CI passed on the newest commit of a Card
    And the code still holds a shortcut tag that the Card fixes
    When Conductor walks the Card
    Then the walk stops at NoShortcuts, and Conductor runs no code review
