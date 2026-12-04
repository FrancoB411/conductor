Feature: Card 40's hand-over scenario never flakes
  As the Owner
  So that a red CI always means a real bug
  I want the scenario "The new copy knows every Card at once" to pass on every run

  Scenario Outline: A local test run with BOARD_POLLER_ENABLED set starts no board Poller
    Given a shell that sets BOARD_POLLER_ENABLED to true
    When an Engineer runs the tests in the <env> env
    Then the app of that test run starts no board Poller

    Examples:
      | env  |
      | test |
      | laws |
