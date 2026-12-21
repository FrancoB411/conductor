Feature: Each table names the home of its data
  As the Owner
  So that I decide once where each kind of state lives, and no table becomes a second source unseen
  I want each table to state its home and its check beside its bound

  Scenario: A table that names no home
    Given a migration that adds a table, whose module declares a Bound and a Remover but no Home
    When CI runs the store test
    Then the test fails and names the table

  Scenario: A copy of Gitea names its delete Card
    Given the table review_scores, which the Owner gives the home "delete"
    When a reader opens its module
    Then the Home paragraph names Gitea as the source and the Card that deletes the table

  Scenario: A link to the red-CI decision record
    Given a guide that links the decision record of red CI
    When a reader opens the link
    Then the record opens under its UTC name, and no other record has the number 0020
