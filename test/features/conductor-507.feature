Feature: The Owner grants a Card with a click
  As the Owner
  So that I start a Card with no typing
  I want my click on a grant option to grant the move

  Scenario: A click grants the move
    Given the TechLead asks with the question tool, and one option is "start conductor#506"
    When the Owner clicks that option
    Then Conductor records one grant of the move of conductor#506, and the TechLead's move_into_build succeeds

  Scenario: Another option grants nothing
    Given the TechLead asks with the question tool, with the options "start conductor#506" and "Not now"
    When the Owner clicks "Not now"
    Then Conductor records no grant

  Scenario: An Engineer's question grants nothing
    Given an Engineer asks with the question tool, and one option is "start conductor#506"
    When the Owner clicks it
    Then Conductor records no grant
