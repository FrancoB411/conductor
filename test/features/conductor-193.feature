Feature: ReviewToDone lists only the Checks that are new in Review
  As the Owner
  So that each rule of the Walk has one place
  I want ReviewToDone to hold no copy of a BuildToReview Check

  Scenario: The ReviewToDone table holds no Check of BuildToReview
    Given the tables of card-lifecycle.md
    When an agent compares the ReviewToDone rows with the BuildToReview rows
    Then no Check name is in both tables

  Scenario: A new commit in Review still shows the Card in Build
    Given a Card in Review
    When the Engineer pushes a new commit and its CI runs
    Then the Walk stops at a BuildToReview Check and the Card shows in Build
