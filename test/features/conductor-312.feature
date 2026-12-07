Feature: A Deploy goes live while the working copy runs

  Scenario: The standby starts beside the working copy
    Given the working copy runs
    When Conductor deploys a new master commit to the free copy
    Then the standby passes its smoke test and takes the lock

  Scenario: Conductor runs with no Erlang distribution
    Given the release that Conductor builds
    When a copy of it starts
    Then it starts no Erlang distribution
