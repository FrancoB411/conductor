Feature: A restart keeps the Engineer limit
  As the Owner
  So that the machine never runs more Engineers than I allow
  I want a restart of a Card with no running Engineer to wait for a free slot

  Scenario: The limit is full
    Given the Engineer limit is 2 and two Engineers run
    And the Engineer of a third Card in Build does not run
    When the TechLead sends restart_engineer for the third Card
    Then Conductor starts no Engineer
    And the reply says that the Card waits in the Build queue and names its place

  Scenario: A slot is free
    Given the Engineer limit is 2 and one Engineer runs
    And the Engineer of a second Card in Build does not run
    When the TechLead sends restart_engineer for the second Card
    Then Conductor starts its Engineer

  Scenario: The Engineer runs
    Given the Engineer limit is 2 and two Engineers run
    When the TechLead sends restart_engineer for one of them
    Then Conductor restarts that Engineer
