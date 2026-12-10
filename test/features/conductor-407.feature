Feature: The test suite runs in parallel partitions
  As an Engineer
  So that each Card waits less for its tests
  I want CI and mix precommit to run the test suite in partitions at the same time

  Scenario: Each partition has its own database
    Given the suite split into N partitions
    When the partitions run at the same time
    Then each one writes to its own SQLite file, and every test passes

  Scenario: Coverage covers every partition
    Given the partitions have run
    When CI builds the coverage report
    Then the report holds the lines of all partitions, and the changed-line check reads it as before

  Scenario: The suite is faster
    Given the same commit
    When CI runs the test job with partitions and without
    Then the PR gives both wall times, and the partitioned run is faster
