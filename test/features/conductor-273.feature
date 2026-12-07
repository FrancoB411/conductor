Feature: One place for each Engineer
  As the TechLead
  So that each Engineer runs as its Card's Linux user, with no second path
  I want the Adapter to drop the place of the Engineer folder

  Scenario: No Engineer runs in the Engineer folder
    Given no tmux session card-* of the Linux user of Conductor
    When the Adapter lists, starts or stops an Engineer
    Then it acts only as the Card's Linux user

  Scenario: The Linux user of Conductor sends no Engineer token
    Given an Engineer token of a Card in Build
    When a process of the Linux user of Conductor sends a Query with it
    Then the API answers 401
