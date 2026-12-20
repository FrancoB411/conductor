Feature: The merge budget reads Gitea's times
  As the Owner
  So that the merge budget reads true times from their one home, Gitea
  I want Conductor to read each green and merge time from Gitea, and to keep no copy

  Scenario: A late read keeps the true merge time
    Given Gitea merged a pull request at 10:00, and Conductor was down until 10:20
    When the StateKeeper computes the merge budget
    Then the merge budget counts that merge with its merge time of 10:00

  Scenario: A late read keeps the true green time
    Given CI turned green on a Card in Review at 09:00, and the GitHost Sensor first read it at 09:05
    When the StateKeeper gives the Stops of the Card
    Then the Card's wait to merge counts from 09:00

  Scenario: No code reads or writes the table
    Given the merge of this Card
    When a reader searches lib/ for merge_times
    Then the reader finds only the shortcut tag that marks the table for card conductor#615
