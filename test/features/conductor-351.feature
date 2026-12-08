Feature: The scenario of card 338 runs on one clock
  Scenario: The unlink scenario in any test order
    Given the scenario "The TechLead unlinks a stale dependency"
    When the full test suite runs with any seed
    Then the scenario passes, and each of its Stops begins before it ends
