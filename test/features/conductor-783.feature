Feature: A deploy that ran out of time runs again
  As the Owner
  So that each merged change goes live without help
  I want Conductor to try again when only the time ran out

  Scenario: The build runs out of time
    Given a build that passed its time limit
    When 10 minutes have passed and no newer commit is on master
    Then Conductor builds the same commit again

  Scenario: The third try runs out of time
    Given the same commit ran out of time three times
    When Conductor looks at master again
    Then it does not try that commit again
    And the TechLead's to-do list names the commit, the step and the load

  Scenario: The code is broken
    Given a build that ended with a compile error
    When Conductor looks at master again
    Then it does not try that commit again
