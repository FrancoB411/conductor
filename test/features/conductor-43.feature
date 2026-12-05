Feature: The start logic of Conductor is Elixir code
  As the Owner
  So that an Engineer changes and tests the start of Conductor in Elixir, as it does the rest of Conductor
  I want make start to run a Mix task, with only the bootstrap in shell

  Scenario: make start runs the Mix task of the run copy
    Given the run copy at origin/master holds the Mix task conductor.start
    When the TechLead runs make start
    Then start.sh runs mix conductor.start in the devShell of the run copy
    And the Mix task starts Conductor in the tmux session conductor

  Scenario: A build that fails leaves the old Conductor running
    Given a running Conductor
    And a commit on origin/master that does not compile
    When the TechLead runs make start
    Then make start exits with an error
    And the old Conductor keeps running in the tmux session conductor

  Scenario: An old Conductor that does not stop blocks the new one
    Given a running Conductor whose process does not exit after its session stops
    When the Mix task conductor.start runs
    Then no new tmux session conductor starts
    And the Mix task exits with an error that names the process of the old Conductor

  Scenario: The Mix task starts no Poller of its own
    Given a running Conductor with its Poller on
    When the Mix task conductor.start runs
    Then the Mix task starts no Conductor application in its own process
    And only the new tmux session conductor runs a Poller after the start

  Scenario: No token is an argument of a command
    Given Conductor's .env holds the read and merge tokens
    When the Mix task conductor.start starts Conductor
    Then no command that the Mix task runs has a token in its arguments
    And only the user can read the env file of the new session
