Feature: CI refuses a guide in which data acts
  As the Owner
  So that each new AI session learns the right language from our guides
  I want CI to refuse a sentence in which data acts

  Scenario: An Engineer adds a wrong sentence
    Given a pull request that adds "The table holds each Stop." to a guide
    When CI checks the pull request
    Then CI is red
    And the log names the file, the line, and the words "table holds"

  Scenario: The guides are right
    Given the guides and the prompts of master after this Card
    When CI checks them
    Then CI finds no sentence in which data acts
