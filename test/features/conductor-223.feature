Feature: An Engineer's input box holds no suggested prompt
  As the Owner
  So that a stray Enter never sends a false TechLead message or a merge
  I want each Engineer session started with prompt suggestions turned off

  Scenario: The Engineer settings turn prompt suggestions off
    Given a Card in Build
    When Conductor writes the Engineer's settings and starts the Engineer
    Then the settings turn prompt suggestions off

  Scenario: The input box is empty after a turn
    Given an Engineer session that Conductor started
    When the Engineer's turn ends
    Then the input box holds no suggested text
