Feature: Each Engineer shows in the Owner's sidebar
  As the Owner
  So that I can see and open every Engineer from the Claude desktop app
  I want Conductor to start each Engineer with Remote Control, named for its Card

  Scenario: A new Engineer starts with Remote Control
    Given a Card with no clone and no session
    When the Owner drags the Card into Build
    Then Conductor starts claude with the name card-<repo>-<n> and Remote Control named card-<repo>-<n>
    And the Card is the first prompt, as before

  Scenario: An Engineer started again starts with Remote Control too
    Given a Card whose clone exists and whose session stopped
    When Conductor starts the Engineer of the Card again
    Then Conductor starts claude with the same name and Remote Control, and clones nothing
