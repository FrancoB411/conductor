Feature: A Card moves from Draft to Done through the whole loop
  As the Owner
  So that every later card builds a part of a loop that already works end to end
  I want one Card to go from Draft to Done through every part of the Conductor loop

  Scenario: The Owner moves the Card into Build
    Given a Card in Draft on the test GitHost
    When the Owner moves the Card into the Build column
    Then Conductor shows the Card in Build

  Scenario: The Engineer opens a pull request
    Given a Card in Build
    When the Engineer opens a pull request for the Card
    Then Conductor shows the Card in Review

  Scenario: Conductor merges a green pull request
    Given a Card in Review
    When CI passes on its pull request
    Then Conductor merges the pull request, and Conductor shows the Card in Done

  Scenario: Conductor merges once
    Given a Card in Review whose CI passed
    When the StateKeeper publishes the same Event two times
    Then Conductor merges the pull request one time

  Scenario: Only Conductor and the Owner merge
    Given the merge action of the policy
    When the system Scope, the Owner's Scope and an Engineer's Scope ask the Authorizer
    Then the Authorizer allows the system Scope and the Owner, and refuses the Engineer
