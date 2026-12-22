Feature: One store of machine metrics on Workstation-1
  As the Owner
  So that a machine that runs out of memory or disk is seen days before it stalls
  I want Conductor's root setup to run VictoriaMetrics and node_exporter on Workstation-1

  Scenario: The Owner runs the one-time setup
    Given Conductor's flake gives VictoriaMetrics and node_exporter
    When the Owner runs scripts/setup-session-helper.sh on dendral-session as root
    Then the root step builds both from the flake with a garbage-collection root, as it does for Podman
    And it installs and starts the units conductor-metrics and conductor-node-exporter

  Scenario: The store keeps 30 days
    Given VictoriaMetrics runs with a retention of 30 days
    When node_exporter has run for one hour
    Then a query of node_memory_MemAvailable_bytes for Workstation-1 gives a value for each minute of that hour

  Scenario: The server pushes its metrics
    Given the server's agent of card Dendral-Platform#829 sends to port 8428 over Tailscale
    When VictoriaMetrics receives the samples
    Then a query with the label host="dendral-server" gives the server's memory

  Scenario: A reboot
    Given both units are installed
    When Workstation-1 boots
    Then systemd starts both units before the unit conductor
