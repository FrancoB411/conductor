Feature: Conductor starts with one command
  As the Owner
  So that a restart never leaves the Cards with no Conductor
  I want one command that starts or restarts Conductor alone

  Scenario: The Owner starts Conductor when none runs
    Given no tmux session named conductor
    When the Owner runs the start command
    Then the tmux session conductor runs Conductor at the newest commit of master, with its Poller on

  Scenario: The Owner restarts Conductor while Engineers work
    Given Conductor runs, and two Engineers run in their tmux sessions
    When the Owner runs the start command
    Then a new Conductor runs, and both Engineer sessions and the harness still run

  Scenario: Conductor reads its tokens from its own .env
    Given Conductor's .env holds the read and merge tokens, and no GITEA_ variable is set
    When the Owner runs the start command
    Then Conductor reads the Board with the read token and merges with the merge token

  Scenario: Conductor starts Engineers in the folder from its environment
    Given the start command sets the Engineer folder to a folder the user owns
    When the Owner drags a Card into Build
    Then the Engineer starts with that folder, and its clone is in the home of its Card's Linux user, with no setting typed in iex

  Scenario: The start command refuses with no token
    Given no read token in the environment or in .env
    When the Owner runs the start command
    Then Conductor does not start, and the command names the missing variable and never its value
