Feature: Conductor moves a Card on the board's data
  As the Owner
  So that a Card I start never waits on a hand step, and the board shows where it is
  I want Conductor to start an Engineer when I drag a Card into Build, and to move the Card on its pull request

  Scenario: The owner's drag into Build starts an Engineer
    Given a valid Card in the Draft column of the Conductor project
    When the Owner drags the Card into the Build column
    Then within 10 seconds Conductor starts one Engineer on the Card in its own clone
    And the Card gets the Building label

  Scenario: A Card in Build gets one Engineer only
    Given a Card in Build with a running Engineer
    When Conductor restarts and reads the board again
    Then Conductor starts no second Engineer on the Card

  Scenario: A Card whose pull request passed CI moves to Review
    Given a Card in Build whose pull request says "Closes" the Card and whose CI passed
    When Conductor reads the board
    Then Conductor moves the Card into the Review column

  Scenario: A Card whose pull request merged moves to Done
    Given a Card in Review whose pull request the Owner merged
    When Conductor reads the board
    Then Conductor moves the Card into the Done column
