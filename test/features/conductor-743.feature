Feature: The filter hides each form of a secret that Conductor meets
  As the Owner
  So that no secret stands in a text that Conductor shows
  I want the filter to know the forms that our tools print

  Scenario: The header of Gitea
    Given an error text with an Authorization header of the form "token" and a secret
    When Conductor puts the text into a to-do list
    Then the text shows [REDACTED] in the place of the secret

  Scenario: A map of Elixir
    Given an error text with a map whose key "token" points to a secret
    When Conductor puts the text into a to-do list
    Then the text shows [REDACTED] in the place of the secret

  Scenario: A normal sentence stays
    Given a text that says "the token of the session ended"
    When the filter reads it
    Then the text stays as it is
