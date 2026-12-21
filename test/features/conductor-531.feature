Feature: Each Stop names the Check that stops the walk
  As the Owner
  So that a Stop and the walk never disagree on why a Card waits
  I want each Stop to take its Cause from the Check that stops the walk

  Scenario: A branch behind master lacks a job that master added
    Given a Card in Build whose CI is green, whose branch is behind master, and whose branch does not run a job that master's CI files name
    When the time "No CI started after" passes
    Then the Card has no ci-running Stop, and the TechLead's to-do list holds no "No CI started" item for it

  Scenario: CI is red
    Given a Card in Build whose walk stops at CIGreen, and whose Engineer is idle
    When a Clock Fact comes
    Then the Card's Stop has the Cause ci-failed

  Scenario: The code review spent its budget
    Given a Card in Review whose walk stops at CodeReviewPassed with Fail
    When a Clock Fact comes
    Then the Card's Stop has the Cause tech-lead-decision

  Scenario: A blocked Card in Draft
    Given a Card that the Owner moved into Build, whose walk stops at NoBlockers
    When a Clock Fact comes
    Then the Card's Stop has the Cause blocked, and its text names each blocker
