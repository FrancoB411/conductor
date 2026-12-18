Feature: Conductor ends an Engineer only from what Gitea says of its Card
  As the Owner
  So that a restart of Conductor never ends a running Engineer
  I want Conductor to read the Card from Gitea before it ends the Engineer of a Card that it holds no Facts of

  Scenario: Conductor starts empty while an Engineer runs
    Given an Engineer runs on a Card in Build, and the StateKeeper holds no Facts of the Card
    When the Engineers Sensor sends its Fact before the first Board read
    Then Conductor picks no stop_engineer Command for the Card, and the Engineer keeps its user and clone

  Scenario: The Card went to Done while Conductor was down
    Given an Engineer runs on a Card that the Owner moved into Done, and the StateKeeper holds no Facts of the Card
    When the Board Sensor reads the Card from Gitea
    Then Conductor ends the Engineer with the reason done

  Scenario: The Owner took the Card off the Board
    Given an Engineer runs on a Card that is on no Board, and the StateKeeper holds no Facts of the Card
    When the Board Sensor reads the Card from Gitea
    Then Conductor ends the Engineer with the reason off_board
