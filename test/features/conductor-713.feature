Feature: A bare number names a Draft Card after a restart
  As the Owner
  So that one short line always starts the Card that I mean
  I want Conductor to find a Draft Card by its number after a restart too

  Scenario: The Owner starts a Draft Card after a Deploy
    Given conductor#712 is in Draft on the Board
    And Conductor started again after the Card was filed
    When the Owner types "build 712" in the TechLead chat
    Then the TechLead has one grant to move conductor#712 into Build

  Scenario: Two repos have a Draft Card with that number
    Given conductor#712 and Dendral-Platform#712 are in Draft on the Board
    And Conductor started again after both Cards were filed
    When the Owner types "build 712" in the TechLead chat
    Then the line makes no grant
    And the answer names both Cards
