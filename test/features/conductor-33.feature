Feature: An Engineer gets a Fresh Start after a second failure
  As the Owner
  So that an Engineer that fails twice starts again from the full context, not from its narrow focus
  I want Conductor to clear the Engineer's session and give it its first prompt again

  Scenario: CI fails once
    Given a Card's pull request whose CI passed or never ran
    When CI fails on the pull request's newest commit
    Then Conductor does not clear the Engineer's session

  Scenario: CI fails a second time
    Given CI failed on one commit of a Card's pull request
    When CI fails on a newer commit of the same pull request
    Then Conductor clears the Engineer's session and gives it its first prompt again

  Scenario: The Engineer goes on from its own work
    Given an Engineer whose session Conductor cleared
    When the Engineer reads its first prompt
    Then the prompt tells it to read AGENTS.md and the Card before the code, and to judge the work of its branch and pull request against the Card
