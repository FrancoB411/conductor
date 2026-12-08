Feature: A Card that waits its turn for an Engineer is no Delay
  Scenario: The Engineer limit is full
    Given the Engineer limit is 1
    And an Engineer works on a Card in Build
    When the Owner moves a second Card into Build
    Then the second Card shows "waiting for an Engineer"
    And after 11 minutes Conductor has sent no Delay for the second Card

  Scenario: The Card gets its turn
    Given a Card that waits for an Engineer
    When the first Card leaves Build
    Then Conductor starts the Engineer of the waiting Card
    And its Stop "waiting for an Engineer" ends
