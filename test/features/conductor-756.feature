Feature: No spelling of a secret shows it
  As the Owner
  So that no secret reaches a screen or a log
  I want each filter to hide a secret in each form that our tools print

  Scenario: The login header is an entry of an Elixir list or a JSON object
    Given a failed test prints the header with its name in quotes
    When Conductor shows the log tail of that test
    Then the value is hidden and the name stays

  Scenario: A map stands inside an inspected string
    Given a log line holds a map with a secret, and a backslash before each quote
    When Conductor shows the log line
    Then the value is hidden and the name stays

  Scenario: The value holds an escaped quote
    Given a secret in quotes with an escaped quote in its middle
    When Conductor shows the text
    Then no part of the value shows, before or after the escaped quote

  Scenario: A sentence names the header
    Given a sentence with the word "authorization" and no value
    When Conductor shows the sentence
    Then the sentence stays as it is
