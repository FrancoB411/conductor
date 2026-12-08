Feature: An Engineer never gets its own comment back
  As the TechLead
  So that an Engineer spends no turn on its own words
  I want each comment of an Engineer to carry the mark from=engineer

  Scenario: An Engineer comment without the mark
    Given the Engineer of a Card in Build
    When the Engineer writes a comment on its Card and leaves out the mark from=engineer
    Then the comment on the Card ends with the mark from=engineer
    And Conductor does not tell the Engineer of a new comment
