Feature: The milestone is the Epic

  Background:
    Given the milestone 7 "Owner-zone dates" of the repo conductor
    And its description holds a gherkin block with the Scenario "An evening is still today"

  Scenario: A Card of the milestone is a Card of the Epic
    Given the Card conductor#417 is in the milestone 7 and its text has no Epic line
    And the Epic test of conductor#417's newest commit does not hold "An evening is still today"
    When the GitHost Sensor reads conductor#417
    Then the Check EpicTestMatchesFeature gives Fail for conductor#417

  Scenario: The merge that makes the Epic test pass closes the milestone
    Given the Epic test on the merged commit of conductor#417 holds the Feature and carries no gap tag
    When conductor#417 steps into Done
    Then CloseEpic writes one comment on conductor#417 that names the commit
    And CloseEpic closes the milestone 7

  Scenario: A plain milestone is no Epic
    Given the milestone 1 "Feature parity" has no gherkin block in its description
    And the Card conductor#500 is in the milestone 1
    When the GitHost Sensor reads conductor#500
    Then the Check EpicTestMatchesFeature gives Pass for conductor#500
