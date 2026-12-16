Feature: Conductor drops the unused table burn_downs
  As the Owner
  So that the database holds only the tables that Conductor uses
  I want Conductor to drop the table burn_downs

  Scenario: The database migrates
    Given a database with the table burn_downs
    When Conductor runs its migrations
    Then the database has no table burn_downs

  Scenario: The migration rolls back
    Given a database without the table burn_downs
    When Conductor rolls back the newest migration
    Then the database has the table burn_downs with its old columns

  Scenario: The old copy runs on the new schema
    Given the code of card 487 runs as the old copy
    When the standby runs the migration that drops burn_downs
    Then the old copy keeps working, because it reads and writes no table burn_downs
