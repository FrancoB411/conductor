Feature: The setup warns only about an old root copy
  As the Owner
  So that I trust a warning and run a command only when it helps
  I want the setup to compare with the newest copy that Conductor runs

  Scenario: Green is newer than Blue
    Given Green holds the newest master and Blue holds the merge before it
    When the Owner runs the setup from the newest master
    Then the setup prints no warning

  Scenario: Blue is newer than Green
    Given Blue holds the newest master and Green holds the merge before it
    When the Owner runs the setup from the newest master
    Then the setup prints no warning

  Scenario: The root copy is old
    Given both copies hold a newer command than the root copy
    When the root step runs at a start of Conductor
    Then the setup names each file that differs, the copy that it read, and the command to run
