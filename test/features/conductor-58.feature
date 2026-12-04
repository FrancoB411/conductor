Feature: Conductor ends the Engineer of a Card in Done
  As the Owner
  So that the Sidebar shows only the Engineers of Cards that are not done
  I want Conductor to end the Engineer of each Card when the Card gets to Done

  Scenario: Conductor ends the Engineer when its Card gets to Done
    Given a Card in Review whose Engineer runs
    When Conductor merges the pull request of the Card
    Then Conductor ends the Engineer, and the Owner no longer sees it in the Sidebar within 2 minutes

  @claude_code
  Scenario: Conductor ends the Engineer the way a person does
    Given a Card in Done whose Engineer runs
    When Conductor ends the Engineer
    Then Conductor types "/exit" into the Engineer's session first, and ends the tmux session only when Claude Code does not quit in time

  Scenario: A restart of Conductor does not leave an Engineer behind
    Given a Card in Done whose Engineer runs
    When the Owner restarts Conductor before Conductor ends the Engineer
    Then Conductor ends the Engineer after the restart

  Scenario: Conductor ends each Engineer once
    Given a Card in Done whose Engineer Conductor ended
    When the StateKeeper publishes another Event of the Card
    Then Conductor runs no second Stop Command, and starts no Engineer for the Card

  Scenario: A Card that the Owner takes off the Board ends its work
    Given a Card in Build or Review whose Engineer runs
    When the Owner takes the Card off the Board
    Then Conductor ends the Engineer, the same way as for a Card in Done
    And Conductor cancels the queued Commands of the Card, so no Command runs for it
