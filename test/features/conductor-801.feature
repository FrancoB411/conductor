Feature: The processor warning measures the processors
  As the Owner
  So that I spend no time or money on a server that has room
  I want a warning only when the processors of a machine are really busy

  Scenario: The load jumps and the processors have room
    Given a machine whose load is 2 for each CPU thread and whose processors are 40% busy
    When Conductor reads the capacity signals
    Then the to-do list has no warning about its processors

  Scenario: The processors are busy for 30 minutes
    Given a machine whose processors were 95% busy on average for 30 minutes
    When Conductor reads the capacity signals
    Then the to-do list names the machine, the value and the limit of 90%

  Scenario: A CI run keeps the processors busy for a short time
    Given a machine whose processors were 95% busy for 10 minutes and 10% busy for the 20 minutes before
    When Conductor reads the capacity signals
    Then the to-do list has no warning about its processors
