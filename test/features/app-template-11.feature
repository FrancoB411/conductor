# The example feature file: the scenarios of the template card app-template#11, run by
# app_template_11_test.exs. A new app deletes both files when its first card adds its own feature file.
Feature: New apps run their scenarios with Cabbage
  As Franco
  So that every new app tests its cards' scenarios in Elixir from its first day
  I want every card in a new app to prove its scenarios in mix test

  Scenario: A card's scenarios run in mix test
    Given an app made from the template
    When a card adds a feature file and the steps that run it
    Then mix test runs each scenario of that file

  Scenario: A feature file that nothing runs fails the tests
    Given any feature file in an app made from the template
    When no test runs it
    Then mix test fails and names the file
    And a feature file that a test runs, or no feature file at all, passes

  Scenario: A new app's tests still pass after Gitea fills in its name
    Given a new app that Gitea makes from the template
    When Gitea fills in the app's name
    Then the new app's tests still pass

  Scenario: Cabbage never reaches production
    Given an app made from the template
    When its production dependencies are listed
    Then Cabbage is not among them
