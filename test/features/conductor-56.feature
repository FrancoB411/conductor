# The scenarios of dendral/conductor#56, run by conductor_56_test.exs.
Feature: Code that nothing calls fails the build
  As the Owner
  So that lib/ holds only code that production runs, and no Engineer can ignore the check
  I want mix_unused to fail the build on each public function of lib/ that no code of lib/ calls

  Scenario: A public function with no caller fails the build
    Given a public function in lib/ that no module of lib/ calls
    When the Engineer runs mix precommit
    Then it fails and names the function, its file and its line

  Scenario: A function that only a test helper calls fails the build
    Given a public function in lib/ that only a module of test/support/ calls
    When CI runs
    Then it fails and names the function

  Scenario: An exception with its reason passes
    Given a function on the unused list of mix.exs, with a comment that gives its reason
    When the Engineer runs mix precommit
    Then it passes

  Scenario: Master passes
    Given the conductor repo after this Card
    When CI runs
    Then the unused check passes, and each line of the unused list has a reason
