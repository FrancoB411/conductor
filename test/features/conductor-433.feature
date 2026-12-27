Feature: put_in_draft refuses a Card that breaks the Card spec
  As the Owner
  So that each Card that I start really starts
  I want Conductor to check the text of a Card before I see it

  Scenario: A Card with no Out of Scope stays off the Board
    Given a Card on no board, whose text has each required section but "### Out of Scope"
    When the TechLead calls the tool put_in_draft for the Card
    Then the Card is on no board
    And the Action log shows put_in_draft "stopped: Card spec: no section ### Out of Scope"

  Scenario: A Card that keeps each rule goes into Draft
    Given a Card on no board, whose text keeps each rule of the Card spec
    When the TechLead calls the tool put_in_draft for the Card
    Then the Card is in Draft on its board
