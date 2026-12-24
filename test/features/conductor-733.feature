Feature: The Owner sees the Card output of each day
  As the Owner
  So that I see early that the output falls, and look for the cause
  I want a graph of the Cards done on each day

  Scenario: The last 30 days
    Given Conductor saved the measures of the last 29 days
    When the Owner opens the Progress page
    Then the tile "Cards done per day" draws a line over the 30 days
    And the line to today is dashed, because today is not over
    And the count of today is the same as "Merged today"

  Scenario: The note compares two weeks
    Given 168 Cards got done in the last 7 full days and 91 in the 7 days before
    When the Owner reads the note of the tile
    Then it says "24 a day in the last 7 days · 13 a day in the 7 days before"
    And it names the best day and its count

  Scenario: A day with no saved measures
    Given Conductor has no saved measures for one of the days
    When the Owner opens the Progress page
    Then the line has a gap at that day, not a zero

  Scenario: A day with no Card done
    Given a day with saved measures and no merged Card
    When the Owner opens the Progress page
    Then the line stands at zero on that day
