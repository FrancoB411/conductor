Feature: A passed code review holds across an update from master
  As the Owner
  So that a green Card merges without a second review of the same change
  I want Conductor to keep a passed review when only master's commits come into the branch

  Scenario: Conductor updates a passed branch from master
    Given a Card whose review passed at commit A
    And Conductor updates the branch from master to commit B, and master changed no file of the pull request
    When the walk stops at CodeReviewPassed for B
    Then ReviewCode writes a pass of B that names A, and the Reviewer gets no call

  Scenario: The Engineer pushes a change after a pass
    Given a Card whose review passed at commit A
    When the Engineer pushes commit B, which changes a file of the pull request
    Then ReviewCode calls the Reviewer once for B

  Scenario: A guide rule changes on master
    Given a Card whose review passed at commit A
    When master changes the text of a RULE row, and Conductor updates the branch to commit B
    Then ReviewCode calls the Reviewer once for B
