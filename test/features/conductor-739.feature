Feature: The stop command stops Conductor
  As the Owner
  So that I trust the word "stopped"
  I want "conductor stop" to end each copy that runs

  Scenario: The Owner stops Conductor right after a Deploy
    Given the new copy took the Lock 2 minutes ago, and the old copy watches it
    When the Owner types "conductor stop"
    Then no copy of Conductor runs
    And the file deploy-failed names no commit

  Scenario: The Owner stops Conductor on a quiet day
    Given one copy holds the Lock and no other copy runs
    When the Owner types "conductor stop"
    Then no copy of Conductor runs
    And the sessions of the TechLead and the Engineers keep running

  Scenario: A new copy crashes after a Deploy
    Given the new copy holds the Lock and the old copy watches it
    When the new copy crashes with no stop command
    Then the old copy takes the Lock back, as today
