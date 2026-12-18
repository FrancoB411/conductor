Feature: Conductor keeps no code that nothing reads or runs
  As the Owner
  So that each line of Conductor serves a running path
  I want Conductor to stop writing unread Stop fields and to delete its one-time tasks

  Scenario: A new Stop
    Given an idle Engineer on a Card in Build whose CI runs
    When the StateKeeper starts a Stop for the Card
    Then the new row of stops holds its Card, Cause, text and start
    And its columns engineer and last_hook are empty

  Scenario: The old copy during the deploy
    Given the old copy runs on the database during a blue and green deploy
    When the old copy writes a Stop with engineer and last_hook
    Then the write succeeds, because both columns stay

  Scenario: The one-time tasks are gone
    Given master after the merge
    When a developer runs mix help
    Then the list holds no conductor.repair_links and no conductor.prune_branches
