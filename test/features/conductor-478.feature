Feature: No Linux user outlives its Card
  As Franco
  So that the workstation holds only the users of Cards that work
  I want each Card's end to delete its Linux user

  Scenario: The Engineer runs when the Card ends
    Given a Card whose Engineer runs
    When the Card ends
    Then Conductor ends the Engineer and deletes the Card's Linux user

  Scenario: The Engineer ended before the Card
    Given a Card whose Engineer session ended while the work went on
    When the Card ends
    Then Conductor deletes the Card's Linux user

  Scenario: The clone holds files that are not committed
    Given a Card whose clone holds an untracked folder
    When the Card ends
    Then Conductor deletes the Card's Linux user
