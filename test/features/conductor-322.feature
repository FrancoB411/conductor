Feature: run_check_again runs the code review again
  As the TechLead
  So that a wrong saved review never leaves a Card waiting for the Owner
  I want a request to run CodeReviewPassed again to review the same commit once more

  Scenario: The TechLead runs CodeReviewPassed again on a reviewed commit
    Given a Card whose pull request head has a failed code review
    When the TechLead calls run_check_again for the Card and CodeReviewPassed
    Then Conductor posts a new code review of that commit on the Card

  Scenario: A review is not repeated without a request
    Given a Card whose pull request head has a code review
    When the Card changes with no request to run a Check again
    Then Conductor posts no new code review of that commit
