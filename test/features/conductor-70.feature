Feature: Each Card's risk and payback decide how we check it and what we build next
  As the Owner
  So that each Card gets the checks its risk needs, and we build first the Card that saves the most time per hour of work
  I want a risk Check that scores each Card and picks its check list, and the Ready Cards ranked by payback

  Scenario: The risk Check lists the risks
    Given a Card in review
    When the risk Check runs
    Then it lists at most 5 risks, each with likelihood, impact, undo, found by and response, and gives a Score with its reason

  Scenario: An unhandled high risk fails
    Given a Card with an irreversible step and no Owner approval in its text
    When the risk Check runs
    Then that risk has impact high and undo no, and the Check fails with the change the Card needs

  Scenario: A text-only Card gets the short check list
    Given a Card whose diff changes only Markdown files
    When the risk Check runs
    Then it says "No risk above low." and the Card's check list has the secret scan and not the test suite

  Scenario: Ready Cards are ranked by payback
    Given Card A saves 3 hours a week with an estimate of 6 hours, and Card B saves 1 hour a week with an estimate of 8 hours
    When the Owner opens the ranking
    Then Card A is above Card B, with "payback 2 weeks" and "payback 8 weeks"

  Scenario: A Card with no value in hours is named, not hidden
    Given a Ready Card that names no saving in hours
    When the Owner opens the ranking
    Then the Card is at the bottom with "no saving in hours"

  Scenario: The estimate is checked after the merge
    Given a merged Card with an estimate of 6 hours and 9 hours of work
    When the Owner opens the ranking
    Then the Card shows "estimate 6 h, actual 9 h"
