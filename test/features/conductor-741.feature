Feature: A closed Card gets no Engineer
  As the TechLead
  So that no Engineer works on a Card that is over
  I want a closed Card to leave the Build queue

  Scenario: The TechLead closes a Card in Build
    Given the Engineer of Card A runs, and Card A is in Build
    When the TechLead closes the issue of Card A
    Then Conductor stops the Engineer
    And Conductor starts no new Engineer for Card A at any later pass

  Scenario: Conductor restarts with a closed Card in Build
    Given Card A is closed and still in the column Build
    When Conductor starts
    Then Conductor starts no Engineer for Card A

  Scenario: The TechLead opens the Card again
    Given Card A is closed and in the column Build
    When the TechLead opens the issue of Card A again
    Then Card A waits in the Build queue as before
