Feature: Conductor closes an Epic when its Scenarios pass
  As the Owner
  So that an Epic closes exactly when its goal is met
  I want Conductor to run the Epic test after each merge of a Card of the Epic

  Scenario: The last Card of an Epic merges
    Given an Epic whose Epic test fails only on one Scenario
    And a Card of the Epic that makes that Scenario pass
    When the Card merges
    Then Conductor closes the Epic with one comment that names the merge

  Scenario: A Card with a stale Epic test waits in Build
    Given an Epic whose Feature changed after its Epic test was written
    When a Card of the Epic reaches BuildToReview
    Then EpicTestMatchesFeature gives Fail, and the Engineer updates the Epic test
