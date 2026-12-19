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

  # conductor#575: the build queue gets the look of the merge queue.
  Scenario: Each waiting Card shows On deck and its place
    Given the Engineer limit is 1, the Engineer of Card D runs, and A, B and C wait in Build in that order
    When the StateKeeper gives the Build queue
    Then the Engineers panel shows D's Lane card on top, then the strips of A, B and C in that order
    And the pill of A, B and C shows "On deck"
    And the Stop text of A says "next", of B "1 ahead in the build queue", and of C "2 ahead in the build queue"
    And no Stop of A, B or C is a Delay

  Scenario: The Owner moves a Card up, and the places change
    Given the Engineer limit is 1, the Engineer of Card D runs, and A, B and C wait in Build in that order
    When the Owner moves C to the top of the Build column
    Then the Stop text of C says "next", of A "1 ahead in the build queue", and of B "2 ahead in the build queue"
    And the strips show C, A and B in that order

  Scenario: The Card that says "next" gets the next Engineer
    Given the Engineer limit is 1, the Engineer of Card D runs, and A, B and C wait in Build in that order
    When the Engineer of D ends
    Then Conductor starts the Engineer of A
    And the Stop text of B says "next", and of C "1 ahead in the build queue"
