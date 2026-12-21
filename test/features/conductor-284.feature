Feature: A Conductor error names its Command and its error
  As the Owner
  So that a Conductor error never needs a server log to explain it
  I want the Stop to name the failing Command and its last error

  Scenario: A failing Command shows its error on the Card
    Given a Card whose code review Command fails with an error that holds a token
    When the Stop becomes a Delay
    Then the TechLead's to-do item names the Command, its tries and its last error
    And the item holds no token
