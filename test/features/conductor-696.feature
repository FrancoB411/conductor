Feature: A merge waits for the Engineer's answer, and a Deploy loses no review
  As the Owner
  So that master holds what I approved and a Deploy costs no wait
  I want Conductor to merge only after the Engineer acted on the newest comment, and to run a stopped review at once

  Scenario: The TechLead asks for one more push on a green pull request
    Given a reversible Card whose pull request is green and passed its code review
    And its Engineer runs
    When the TechLead writes a new comment on the Card
    Then Conductor does not merge the pull request before the Engineer ends a turn that read the comment

  Scenario: The Engineer pushes after the comment
    Given a merge that waits for the Engineer to act on a comment
    When the Engineer pushes a new commit and ends its turn
    Then Conductor checks and merges the new commit, never the old one

  Scenario: The comment needs no push
    Given a merge that waits for the Engineer to act on a comment
    When the Engineer reads the comment and ends its turn with no push
    Then Conductor merges the pull request

  Scenario: No Engineer runs
    Given a green Card with a new comment and no running Engineer
    When the walk reaches the merge
    Then Conductor merges the pull request

  Scenario: A Deploy stops a code review
    Given a code review that runs in the old copy
    When a Deploy hands the work over to the new copy
    Then the new copy starts the review of that commit again as soon as it takes the lock
    And the Card gets one result for that commit from that request
