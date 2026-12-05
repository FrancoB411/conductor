Feature: Conductor reviews a Card's design before Build
  As the TechLead
  So that a Card reaches Build with a design that meets the bar
  I want one tagged design review of a Draft Card

  Scenario: A review with a blocking finding
    Given a Draft Card whose plan misses a caller of a changed function
    When the TechLead asks for a design review
    Then Conductor posts one comment with a finding tagged blocking and completeness, and the review does not pass

  Scenario: A decisions comment starts no review
    Given a Card with a review
    When the TechLead posts a decisions comment
    Then Conductor starts no new review
