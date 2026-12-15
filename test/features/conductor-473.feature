Feature: Run again runs the code review again
  As Franco
  So that an answer in the PR text gets reviewed with no new commit
  I want run_check_again on CodeReviewPassed to run the code review on the same commit

  Scenario: The review runs again on the same commit
    Given a Card whose code review failed on its newest commit and that Conductor moved back to Build
    When the TechLead runs CodeReviewPassed again
    Then the Action log shows a review_code of that commit, and the statuses show its result

  Scenario: A failed review that ran again gates the Card
    Given a Card whose code review failed on its newest commit and that Conductor moved back to Build
    When the TechLead runs CodeReviewPassed again and the review fails again
    Then the Card stays in Build and its Engineer gets a Fresh Start of the new review

  Scenario: A run again that cannot run says why
    Given a Card whose CI failed on its newest commit
    When the TechLead runs CodeReviewPassed again
    Then the answer of run_check_again names the reason, not "ran_again"
