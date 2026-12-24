Feature: An API error of an Engineer is seen
  As the TechLead
  So that no Card waits for an Engineer that stopped
  I want each turn that ends on an API error to show on my to-do list

  Scenario: The turn of an Engineer ends on a rate limit
    Given a Card in Build whose Engineer works
    When its turn ends with the error rate_limit
    Then the TechLead's to-do list names the Card and the error rate_limit

  Scenario: The Engineer gets a new prompt
    Given a Card on the TechLead's to-do list because of an API error
    When someone types a prompt into the session of its Engineer
    Then the Stop of the Card ends, and the Engineer works

  Scenario: A notice waits for the Engineer
    Given a Comment that waits for the end of the Engineer's turn
    When the turn ends with the error server_error
    Then Conductor types the Comment into the session

  Scenario: The error comes before the answer to a Comment
    Given an Engineer that reads a Comment in its turn
    When the turn ends with the error rate_limit
    Then the Comment still counts as unanswered, and Conductor does not merge the pull request

  Scenario: The session loses its login
    Given a Card in Build whose Engineer works
    When its turn ends with the error authentication_failed
    Then the Card has the Stop "logged out", as today
