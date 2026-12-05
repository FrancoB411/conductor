Feature: The Owner changes one Engineer
  As the Owner
  So that I fix one stuck Engineer without touching the others
  I want Commands that act on one Card's Engineer

  Scenario: The Owner swaps the model of one Engineer
    Given two Cards in Build, each with a running Engineer
    When the Owner sends the Command to swap the model of the first Card to another model
    Then the first Engineer restarts on the new model with its first prompt, and the second Engineer keeps its session

  Scenario: A restart keeps unpushed work
    Given an Engineer with unpushed commits
    When the TechLead restarts it
    Then the clone keeps the commits, and the new session starts in the same clone
