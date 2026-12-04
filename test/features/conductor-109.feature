Feature: The database changes only after the hand-over
  As the Owner
  So that a failed deploy never changes the database under the running copy
  I want the new copy to migrate only after it holds the lock

  Scenario: A failed smoke test changes nothing
    Given commit B adds a migration
    When the standby of B fails its smoke test
    Then the database has no migration of B, and the running copy keeps working

  Scenario: A passed hand-over migrates
    Given commit B adds a migration
    When the standby of B takes the lock
    Then it runs the migration before it starts its work
