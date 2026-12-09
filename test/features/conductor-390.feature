Feature: A merged Card leaves no branch
  As the Owner
  So that the public repo shows master and the branches of open work only
  I want each branch that master already holds deleted, and no unmerged work lost

  Scenario: The branches already merged
    Given the branches of dendral/conductor that master already contains
    When the one-time cleanup runs
    Then each of them is deleted
    And each branch that master does not contain stays, and the PR body lists it for the Owner
