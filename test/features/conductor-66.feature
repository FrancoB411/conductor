Feature: Conductor tells the Engineer when CI ends red
  As the Owner
  So that a Card with a red CI never waits for a human to notice
  I want Conductor to wait while CI runs, and to tell the Engineer once when CI ends red

  Scenario: Conductor waits while CI runs
    Given a Card in Build whose head commit has no CI result yet, or a pending one
    When the StateKeeper walks the Card
    Then the walk stops at CIEnded and Conductor picks no Command

  Scenario: Conductor tells the Engineer once on the first red commit
    Given a Card in Build with one red commit, its head
    When the StateKeeper walks the Card two times
    Then Conductor picks TellEngineer one time, with the head commit as its fingerprint

  Scenario: A second red commit gets the Fresh Start, not a second prompt
    Given a Card in Build with two red commits
    When the StateKeeper walks the Card
    Then Conductor picks the Fresh Start and not TellEngineer

  Scenario: A push makes Conductor wait again
    Given a Card that Conductor told about a red commit
    When the Engineer pushes a new commit and its CI starts
    Then the walk stops at CIEnded again
