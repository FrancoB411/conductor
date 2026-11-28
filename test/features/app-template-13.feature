# The scenarios of app-template#13, run by app_template_13_test.exs.
Feature: Every app's engineer reads the same engineering guidelines
  As Franco
  So that every engineer builds the way we learned to build, in every app
  I want one engineering guidelines file in the app template, linked from every app's AGENTS.md

  Scenario: A new app gets the guidelines
    Given any app made from the app template
    When an engineer starts a card in it
    Then the app has engineering-guidelines.md, and its AGENTS.md links it

  Scenario: Every app holds the same copy
    Given any product app (each repo marked product in scripts/repo-kinds.txt)
    When CI runs
    Then its engineering-guidelines.md matches the app template's, or CI fails and names the app

  Scenario: The guidelines hold the approach and the problems
    Given the engineering guidelines
    When an engineer reads them
    Then they find the test-first approach in layers, the test levels, the fail-fast order, and a table of well-known problems with their standard fixes
