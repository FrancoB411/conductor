Feature: Each request puts a Card in Draft
  As the TechLead
  So that no Card is lost off the Board
  I want Conductor to run each put_in_draft that I send

  Scenario: The Card left the Board after the first request
    Given Conductor put conductor#81 in Draft an hour ago
    And conductor#81 is now on no column of the Board
    When the TechLead calls put_in_draft for conductor#81
    Then conductor#81 is in Draft on the Board

  Scenario: The Card is in Draft already
    Given Conductor put conductor#81 in Draft an hour ago
    And conductor#81 is still in Draft
    When the TechLead calls put_in_draft for conductor#81
    Then the call succeeds
    And the Board holds conductor#81 once, in Draft
