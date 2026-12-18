Feature: One place holds each rule about Commands, columns and the Build order
  As the Owner
  So that no two parts of Conductor disagree about a Card
  I want each of these rules in one place only

  Scenario: A new Command that moves a Card
    Given an Engineer adds a Command module that declares that it moves a Card
    When Conductor compiles
    Then StopTable counts each queued job of that Command as a Command in flight
    And the Engineer edited no other file

  Scenario: A saved Card behind its column
    Given a saved Card whose Stage is Review and whose column is Build
    When the StateKeeper starts
    Then Events marks the Card as behind, by the order of the CommandPicker

  Scenario: A Card that a webhook reads into Build
    Given the newest BuildOrder Fact names Cards A and B
    When a webhook reads Card C into Build
    Then the Build queue holds A and B only
    And the next board reconcile puts C in the Build queue at its place on the Board
