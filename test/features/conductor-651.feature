Feature: A review verdict stands for the Card's text and the pull request's own change
  As the Owner
  So that no Reviewer call is spent on a verdict that cannot change, and a Card change gets its review at once
  I want a passed review to carry over a branch update, and a Card change to rerun the review

  Scenario: A pass carries over a branch update
    Given a passed review of a Card's pull request
    And Conductor updates the branch from master, and master changed RULE text and line numbers of the pull request's files
    When the Card's text is the same as at the review
    Then ReviewCode writes a carried pass and calls no Reviewer

  Scenario: A change of the Card reruns a failed review
    Given a failed review of the newest commit of a Card
    When the TechLead changes the Card's Definition of Done
    Then the code review runs again on that commit, keyed with the digest of the new text, with no push

  Scenario: A change of the Card does not rerun a passed review
    Given a passed review of the newest commit of a Card
    When the TechLead changes a Gaps line of the Card
    Then no new review runs
