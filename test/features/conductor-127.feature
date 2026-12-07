Feature: Every recorded cassette passes the secret filter
  As the Owner
  So that no token or personal address reaches the repo
  I want the cassette filter to change every match in each recorded answer

  Scenario: An escape sits before an address
    Given a Gitea answer with a text that holds "\nalice@example.org"
    When the Engineer records the cassette
    Then the cassette holds "user@example.com" in place of the address

  Scenario: An escape looks like an address
    Given a Gitea answer with a text that holds "\n@PHOENIX.md"
    When the Engineer records the cassette
    Then the filter changes each other address of that answer
