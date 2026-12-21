Feature: A person runs a Check again
  As the TechLead
  So that a Card never waits on a saved result that is wrong
  I want to run one Check of a Card again on demand

  Scenario: The TechLead runs the code review again
    Given a green Card in Build whose saved CodeReviewPassed result came from a timed-out call
    When the TechLead sends the Command to run CodeReviewPassed again for that Card
    Then Conductor drops the saved result and the review runs once more

  Scenario: An Engineer may not run it
    Given an Engineer's Account
    When it sends the same Command
    Then the Authorizer refuses it and names the rule
