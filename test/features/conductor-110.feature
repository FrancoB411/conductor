Feature: The server log has a bound
  As the Owner
  So that Conductor never fills the disk with its own log
  I want each copy's server log to rotate at a fixed size

  Scenario: The log reaches its size
    Given a copy whose server log reaches the size limit
    When the copy writes one more line
    Then the log rotates, and the total log size stays under the bound in capacity.md
