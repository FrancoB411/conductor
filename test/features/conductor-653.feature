Feature: Conductor gets Podman from its own flake
  As the Owner
  So that the Engineers start after any reboot without a Podman path that I type by hand
  I want Conductor's root setup to build, keep and pin the Podman of Conductor's flake

  Scenario: The Owner runs the setup from a plain root shell
    Given a shell with no podman on PATH and no PODMAN variable
    When the Owner runs scripts/setup-session-helper.sh on dendral-session as root
    Then the root step builds the Podman of Conductor's flake
    And it keeps a garbage-collection root for it under /usr/local/lib/conductor
    And it writes session-tools.conf with that Podman's /nix/store path

  Scenario: The build of Podman fails
    Given the root step cannot build the Podman of Conductor's flake
    When the Owner runs the setup
    Then the setup stops with an error that names the failed build
    And it writes no sudo rule, no helper and no command

  Scenario: The pinned Podman is gone at a start
    Given session-tools.conf names a Podman path that no longer exists
    When systemd runs the repair step at a start of the unit conductor
    Then the repair step builds the Podman of the root-owned copy again
    And it pins the new /nix/store path in session-tools.conf

  Scenario: The repair step cannot build the missing Podman
    Given session-tools.conf names a Podman path that no longer exists
    And the root step cannot build the Podman of Conductor's flake
    When systemd runs the repair step at a start of the unit conductor
    Then the start of the unit fails
    And conductor status shows the error that names the failed build
