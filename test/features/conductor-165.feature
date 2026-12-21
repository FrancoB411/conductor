Feature: Conductor reviews a Card's pull request before it merges
  As the Owner
  So that each Card that Conductor merges by itself follows its Card and the guides
  I want a review that checks each requirement once, cites what it breaks, and never loops

  Scenario: A pull request that meets its Card passes and merges
    Given a reversible green Card in Build whose diff meets each Definition of Done line
    When Conductor runs the code review
    Then each row is Pass, the Score and its reason are recorded, and Conductor merges the Card

  Scenario: A finding whose citation does not verify does not block
    Given a review row Fail whose quoted line is not in the Card, a listed guide rule or the diff
    When Conductor records the review
    Then the row is advice and the review passes

  Scenario: A blocking finding goes back with the full context
    Given a review with one verified Fail row on "DOD 2"
    When Conductor records Fail
    Then the Engineer gets a Fresh Start that names the review comment

  Scenario: A later round cannot add a blocking finding
    Given round 1 blocked only on "DOD 2", and the Engineer fixed "DOD 2"
    When round 2 gives a verified Fail on "SCENARIO 3"
    Then "SCENARIO 3" is advice and Conductor merges the Card

  Scenario: A spent budget stops the Card for the TechLead
    Given a Card whose third review still blocks
    When Conductor records the review
    Then Conductor does not merge, and it records a Stop with cause "tech-lead-decision"
