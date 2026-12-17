Feature: The moments after a move, a start and a branch update have a waiter
  As Franco
  So that every alert on my to-do list needs someone
  I want each short moment between Conductor's Commands to name its waiter

  Scenario: An Engineer has just started
    Given Conductor ran start_engineer for a Card in Build, and the Command is done
    And the Engineer has posted no status yet
    When Conductor reads the Card
    Then the Card waits on its Engineer, and it gets no no-reason Stop

  Scenario: A branch update has just finished
    Given Conductor ran update_branch for a Card, and the Command is done
    And CI has reported nothing on the new head commit
    When Conductor reads the Card
    Then the Card waits on CI, and it gets no no-reason Stop

  Scenario: A Card has just moved into Build
    Given the Owner's grant moved a Card into Build
    And Conductor has not started its Engineer yet
    When Conductor reads the Card
    Then the Card waits on Conductor to start its Engineer, and it gets no Stop
    And the no-Rule fallback opens a conductor-error Stop only after 10 minutes with no Command
