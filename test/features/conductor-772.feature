Feature: A container warning means danger
  As the Owner
  So that a true warning is not lost between false ones
  I want Conductor to judge a container by the memory that the kernel cannot free

  Scenario: A container holds much file cache
    Given a container with 97% of its limit as working set and 41% as RSS
    When the Capacity Sensor reads
    Then no warning names the container

  Scenario: A container runs out of memory
    Given a container with 80% of its limit as RSS
    When the Capacity Sensor reads
    Then the TechLead's to-do list holds one item for the container
