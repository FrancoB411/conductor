Feature: The Engineer pushes once per round and leaves master to Conductor
  As the Owner
  So that each Card runs CI as few times as it needs, and burns no tokens on extra rounds
  I want the Engineer told to push once per round and to merge master only on a conflict

  Scenario: The first prompt names when to push
    Given Conductor starts the Engineer of a Card
    When the Engineer reads its first prompt
    Then the prompt says to run make precommit and push once per round, after the work of that round is done

  Scenario: The first prompt leaves master to Conductor
    Given Conductor starts the Engineer of a Card
    When the Engineer reads its first prompt
    Then the prompt says that Conductor updates the branch from master, and that the Engineer merges master only after a merge conflict prompt
