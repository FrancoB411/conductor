Feature: Card 40's hand-over scenario never flakes
  As the Owner
  So that a red CI always means a real bug
  I want the scenario "The new copy knows every Card at once" to pass on every run

  Scenario: The scenario runs many times
    Given the full test suite
    When it runs 50 times with random seeds
    Then the scenario "The new copy knows every Card at once" passes each time
