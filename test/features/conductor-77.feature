Feature: The GitHost Adapter adds a Card to a Board column
  As the Owner
  So that a Command that needs its Card on the Board can put that one Card in Draft, where my move into Build approves it
  I want the GitHost Adapter to add one named Card that is in no column to the column that its caller names

  Scenario: A new Card goes into Draft
    Given a Card that is in no column of the Board
    When the caller adds the Card to the column "Draft"
    Then the Card is in the column "Draft" of the Board

  Scenario: A Card in that column already
    Given a Card in the column "Draft" of the Board
    When the caller adds the Card to the column "Draft"
    Then the GitHost Adapter sends no add call, and the Card stays in "Draft"

  Scenario: A Card in another column
    Given a Card in the column "Build" of the Board
    When the caller adds the Card to the column "Draft"
    Then the GitHost Adapter refuses the add, and its error names the column "Build"
