# The scenarios of dendral/conductor#119, run by conductor_119_test.exs.
# Scenario 4: the test runs the check on the tracked files of this repo. That each Card a tag names exists on Gitea
# needs the network, so the Engineer checks it by hand before the merge, and the pull request lists each Card.
Feature: Every shortcut tag names its upgrade Card
  As the Owner
  So that each shortcut has a Card that removes it
  I want CI to fail a shortcut tag with no ID or no upgrade Card

  Scenario: CI fails a tag with no ID
    Given a commit that adds "# shortcut: one page; the upgrade path is conductor#1"
    When CI runs the shortcut format check
    Then the check fails and names the file, the line and the missing ID

  Scenario: CI fails a tag with no upgrade Card
    Given a commit that adds "# shortcut: [sc-0123abcd] one page"
    When CI runs the shortcut format check
    Then the check fails and names the file, the line and the missing Card

  Scenario: CI passes a full tag
    Given a commit whose tags each have an sc- ID and "the upgrade path is <repo>#<n>"
    When CI runs the shortcut format check
    Then the check passes

  Scenario: Every tag on master passes
    Given master after this Card merges
    When the Engineer runs the shortcut format check on master
    Then the check passes, and each Card that a tag names exists on Gitea
