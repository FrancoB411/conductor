Feature: The Engineers share the workstation

  Scenario: Each test run takes its share
    Given Conductor runs six Engineers on a machine with 14 threads
    When an Engineer runs mix precommit
    Then its BEAM runs with at most the configured schedulers (4 by default)

  Scenario: Heavy runs take turns
    Given the heavy-run limit is 3 and three Engineers run mix precommit
    When a fourth Engineer starts mix precommit
    Then it waits for a free slot and says so in one line
    And it starts when one of the three ends

  Scenario: Each CI job takes its share
    Given the CI runner runs 4 jobs at once on a machine with 14 threads
    When a CI job runs mix test
    Then its BEAM runs with at most 3 schedulers
    And its Playwright run uses at most 2 workers

  Scenario: A run that dies frees its slot
    Given an Engineer holds a heavy-run slot
    When its run is killed
    Then the slot is free again
