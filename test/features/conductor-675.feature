Feature: A refused move keeps the grant
  As the Owner
  So that I grant each start once
  I want a grant to stay live when the Board refuses the move

  Scenario: The Card is on no column of the Board
    Given the Owner granted "start conductor#661"
    And conductor#661 is on no column of the Board
    When the TechLead sends move_into_build for conductor#661
    Then the Board refuses the move
    And the grant of conductor#661 stays live

  Scenario: The TechLead tries again
    Given a live grant whose move the Board refused
    When the TechLead puts the Card in Draft and sends move_into_build again
    Then the Card moves into Build
    And the grant is spent

  Scenario: A move that the Board does
    Given the Owner granted "start conductor#661" and the Card is in Draft
    When the TechLead sends move_into_build
    Then the Card moves into Build and the grant is spent once
