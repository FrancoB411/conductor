Feature: A closed Card gets no new Stop
  As the Owner
  So that the Progress page shows only Cards that can still move
  I want a Card whose issue is closed to get no new Stop, in any column

  Scenario: A closed Card left in Build with a broken spec
    Given a Card whose issue is closed, in the Build column, with no Engineer session
    And its text breaks a rule of SpecValid
    When Conductor walks the Cards
    Then the Card has no open Stop
    And the Owner gets no Delay for it
