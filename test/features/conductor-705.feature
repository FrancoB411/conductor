Feature: One Engineer's memory fault does not stop Conductor
  As the Owner
  So that one Card's fault never stops the other Cards
  I want systemd to keep the unit conductor running when the kernel ends a process of an Engineer

  Scenario: The kernel ends a process of an Engineer
    Given the unit conductor runs, with the session of an Engineer in its group
    When the kernel ends a process of that session because the memory is full
    Then the unit conductor stays active
    And the release of Conductor keeps its process
