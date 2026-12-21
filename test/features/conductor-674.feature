Feature: An Owner step in CI goes to the Owner
  As the Owner
  So that an Engineer never spends rounds on a failure only I can clear
  I want a red job that names an Owner step to stop the Card for me

  Scenario: The PR rules job waits for the Owner's write review
    Given a Card in Build whose newest commit fails only one required check
    And the failed job's log has the line "OWNER STEP: make review-writes REPO=Dendral-Platform PR=954"
    When Conductor reads the failed CI
    Then the Card gets an owner-decision Stop whose text names the step
    And Conductor sends no tell_engineer and no fresh_start for that commit

  Scenario: A red job with no Owner step
    Given a Card in Build whose newest commit fails a required check
    And no failed job's log has a line "OWNER STEP:"
    When Conductor reads the failed CI
    Then Conductor tells the Engineer as before

  Scenario: The Owner did the step
    Given a Card with an owner-decision Stop for an Owner step
    When CI passes on its newest commit
    Then the Stop ends
