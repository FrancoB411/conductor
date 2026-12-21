Feature: A new Lane card slides in
  As the Owner
  So that I see each new piece of work arrive, as the approved motion shows
  I want the Lane cards in front of a new card to slide down and reveal it

  @e2e
  Scenario: An Engineer starts on a Card
    Given the Progress page shows two Lane cards
    When a third Card gets an Engineer
    Then the Lane cards in front of the new card slide down
    And the new card shows in the space that they leave

  @e2e
  Scenario: A Card merges
    Given the Progress page shows three Lane cards
    When one of them merges
    Then the cards move as item 1 of progress-motion.html says

  @e2e
  Scenario: The browser asks for reduced motion
    Given the browser asks for reduced motion
    When a new Lane card joins
    Then no card slides
