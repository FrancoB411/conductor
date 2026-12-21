Feature: The failed commits come from Gitea
  As the Owner
  So that each Card gets its Fresh Start at the second failed commit, also after a restart
  I want Conductor to read the failed commits of a pull request from its commit statuses

  Scenario: A restart keeps two failed commits
    Given a Card in Build whose pull request has two commits with failed CI
    When Conductor starts empty and reads the pull request
    Then the Card's failed commits are both commits, oldest first, and the CommandPicker picks the Fresh Start once

  Scenario: A commit failed while Conductor was down
    Given a Card in Build whose first commit failed CI while Conductor ran, and whose second commit failed while it was down
    When Conductor reads the pull request
    Then the Card's failed commits are both commits

  Scenario: A green commit adds nothing
    Given a Card whose pull request has one commit with failed CI and one with green CI
    When Conductor reads the pull request
    Then the Card's failed commits are the first commit only
