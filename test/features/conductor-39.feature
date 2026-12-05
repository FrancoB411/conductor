Feature: Conductor starts on any machine with Nix
  As the Owner
  So that one copy of Conductor runs on the workstation with the same tools as anywhere else
  I want make start to take its tools from Conductor's own locked Nix devShell

  Scenario: A clean machine starts Conductor with one command
    Given a machine with Nix, git and Conductor's .env, and no Elixir or tmux on PATH
    When the TechLead runs make start in a clean clone of Conductor
    Then Conductor runs in the tmux session conductor with the Elixir and Erlang of the run copy's flake.lock

  Scenario: The run copy's lock picks the tools, not the caller's clone
    Given the TechLead's clone holds an older flake.lock than origin/master
    When the TechLead runs make start
    Then make start builds and starts Conductor in the devShell of the run copy at origin/master

  Scenario: A devShell that fails leaves the old Conductor running
    Given a running Conductor
    And a flake.lock on origin/master whose devShell does not build
    When the TechLead runs make start
    Then make start exits with an error that names the devShell
    And the old Conductor keeps running in the tmux session conductor

  Scenario: A machine with no Nix gets no start
    Given a machine with no nix on PATH, and mix and tmux on PATH
    When the TechLead runs make start
    Then make start exits with an error that names Nix
    And make start builds and starts nothing
