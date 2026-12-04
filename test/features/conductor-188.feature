Feature: Conductor deploys as a production release, and a migration never blocks a deploy
  As the Owner
  So that each merge goes live with no hand fix, and no dev-only code runs in the live copy
  I want Conductor to run a prod release and to migrate safely before the smoke test

  Scenario: A merge with a new migration goes live
    Given a merge to master that adds a column
    When Conductor deploys it on the standby
    Then the standby runs the migration, passes its smoke test and takes the lock

  Scenario: A failed smoke test after a migration leaves the running copy working
    Given a merge whose migration adds a column and whose smoke test fails
    When the deploy stops
    Then the running copy keeps serving on the migrated database, and deploy-failed names the commit

  Scenario: An unsafe migration fails CI
    Given a pull request whose migration drops a column with no explicit marker
    When CI runs
    Then the migration check fails and names the migration and the rule

  Scenario: No dev-only code runs in the live copy
    Given the running copy of Conductor
    When the Owner reads its environment
    Then it is a release of MIX_ENV=prod, and the code reloader and the repo status check are not in it
