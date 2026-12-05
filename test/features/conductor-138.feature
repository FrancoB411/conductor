Feature: Each unbuilt design rule has a pending test that names its card
  As the Owner
  So that I can see what of the design is built, and burn down the rest one card at a time
  I want one pending feature test for each scenario of each card on the Known breaks list

  Scenario: A stub points to its card, its design and its instructions
    Given a card on the Known breaks list
    When pass 3 writes its stubs
    Then conductor_<n>_test.exs has one pending test for each scenario of the card, and each test holds the card link, the guide section link and the instructions

  Scenario: A stub never outlives its card
    Given a pending test whose card is closed
    When CI runs
    Then CI fails and names the test and the closed card
