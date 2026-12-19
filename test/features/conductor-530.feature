Feature: Conductor drops the columns and the table that no code reads
  As the Owner
  So that the database holds only the data that Conductor uses
  I want Conductor to drop stops.engineer, stops.last_hook, session_states.prompted_at and the table refusals

  Scenario: The database migrates
    Given a database with the four old forms
    When Conductor runs its migrations
    Then stops has no columns engineer and last_hook
    And session_states has no column prompted_at
    And the database has no table refusals

  Scenario: The migration rolls back
    Given a database after the migration of this Card
    When Conductor rolls back the newest migration
    Then the two columns, the column and the table exist again with their old types and no rows

  Scenario: The old copy runs on the new schema
    Given the code of card conductor#528 runs as the old copy
    When the standby runs the migration of this Card
    Then the old copy keeps writing Stops and session states, because it reads and writes none of the four
