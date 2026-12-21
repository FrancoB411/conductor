Feature: The Stops wait for a read after each change of a Card
  As the Owner
  So that each Stop and each Delay names a true wait
  I want the StateKeeper to read the Card again before it gives a new Stop

  Scenario: The Engineer pushes a fix after a red CI
    Given CI ended red on the old commit of Card A
    And the Engineer of Card A pushes a new commit
    When the StateKeeper gives the Stops before its next read of Card A
    Then the StateKeeper gives Card A no ci-failed Stop

  Scenario: The code review passes
    Given CI ended green on Card A, before its code review
    And Conductor ends the code review of Card A with a pass
    When the StateKeeper gives the Stops before its next read of Card A
    Then the StateKeeper gives Card A no merge-not-run Stop
    And Conductor sends no Delay for Card A

  Scenario: Master moves past a green Card
    Given CI ended green on Card A, and Conductor merges Card B into master
    When the StateKeeper gives the Stops before the next Build queue Event
    Then the StateKeeper gives Card A no conductor-error Stop

  Scenario: The next read shows a red CI
    Given the Engineer of Card A pushed a new commit, and CI ended red on it
    When the StateKeeper reads Card A
    Then the StateKeeper gives Card A a ci-failed Stop
