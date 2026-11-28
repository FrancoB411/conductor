# The scenarios of app-template#18, run by app_template_18_test.exs.
Feature: Every app's ARCHITECTURE.md has the ask, answer, ack and resolved rule of the messaging system
  As the owner
  So that every app asks and escalates the same way as the harness
  I want every app made from the app template to hold the messaging rules, linked from its ARCHITECTURE.md

  Scenario: A new app has the question rule
    Given any app made from the app template
    When the owner follows the messaging link in its ARCHITECTURE.md
    Then the rule says each question has four messages, ask, answer, ack and resolved, each with one writer

  Scenario: A new app has the escalation rule
    Given any app made from the app template
    When the owner follows the messaging link in its ARCHITECTURE.md
    Then the rule says every escalation to the owner is one message_owner command, and names the answer time budget as an example setting
