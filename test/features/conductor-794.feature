Feature: A draft pull request waits on the TechLead
  As the Owner
  So that an error of Conductor on the to-do list is always a real one
  I want a paused draft to name the person who moves it on

  Scenario: The Engineer paused and the pull request is a draft
    Given a Card in Build with a draft pull request and green CI
    And its Engineer is idle and asked no question
    When 10 minutes pass with no Command of Conductor
    Then the Card's Stop has the Cause "tech-lead-decision"
    And its text names the draft pull request

  Scenario: The Engineer still works on a draft
    Given a Card in Build with a draft pull request
    And its Engineer works
    When Conductor reads the Card
    Then the Card has no Stop

  Scenario: A real wait on Conductor stays an error
    Given a Card in Build with a pull request that is no draft and each Check passed
    When 10 minutes pass with no Command of Conductor
    Then the Card's Stop has the Cause "conductor-error"
