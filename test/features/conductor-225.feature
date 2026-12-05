Feature: The TechLead never blocks on a long command
  As the Owner
  So that I always get an answer from the TechLead
  I want a long command in the foreground refused, with the background form named

  Scenario: A long command in the foreground is refused
    Given the TechLead session
    When the TechLead runs make start in the foreground
    Then the tool policy refuses it, and its use line says to run it in the background

  Scenario: The same command in the background runs
    Given the TechLead session
    When the TechLead runs make start in the background
    Then the tool policy allows it
