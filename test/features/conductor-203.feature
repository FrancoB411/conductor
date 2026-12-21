Feature: The Owner sets the Engineer limit
  As the Owner
  So that only as many Engineers run as the machine and the quota allow
  I want a Card in Build to wait for a free Engineer

  Scenario: A Card waits at the limit
    Given the Engineer limit is 2 and two Engineers run
    When the Owner moves a third Card into Build
    Then no Engineer starts for it, and it stays in Build

  Scenario: The top waiting Card starts when an Engineer ends
    Given two Cards wait in Build
    When one running Engineer ends
    Then Conductor starts the Engineer of the higher Card of the Build column
    And the Card of the ended Engineer waits in the Build queue again

  Scenario: A high change failure rate lowers the limit by one, once
    Given the Engineer limit is 3 and the high threshold is 25%
    And the change failure rate of the last 7 days is 40%
    When the Poller runs two passes
    Then the Engineer limit is 2
    And the Owner sees one Event for the change, not one for each pass

  @e2e
  Scenario: The Controls page matches its approved design
    Given the approved design of the Controls page, and the story states of its components
    When the visual test opens the Controls page in each of its states at 1440 px and 390 px
    Then each picture matches its approved design, and each component matches its story states
