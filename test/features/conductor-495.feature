Feature: Conductor updates only a branch that lacks master
  As Franco
  So that a Conductor error on my to-do list is always real
  I want Conductor to update a branch only when the branch lacks a master commit

  Scenario: A stale merge base
    Given a pull request whose branch holds the newest master, and whose stored merge base is older
    When Conductor walks the Card
    Then MasterCurrent passes, and Conductor runs no update_branch

  Scenario: A branch that truly lacks master
    Given a pull request whose branch lacks the newest master commit
    When Conductor walks the Card
    Then Conductor runs update_branch once, as today

  Scenario: Gitea refuses an update that has nothing to merge
    Given an update_branch that Gitea answers with an error
    When Conductor reads the branch again and it holds the newest master
    Then the Command ends as done, with no Conductor error
