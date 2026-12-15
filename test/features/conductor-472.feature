Feature: A starting Engineer is not a stopped Card
  Scenario: The queue releases a Card
    Given a Card leaves the Build queue
    When Conductor starts its Engineer and no hook has come yet
    Then the Card has no Stop

  Scenario: The Engineer never sends a hook
    Given a Card whose Engineer started 10 minutes ago
    When no hook of its session has come
    Then the Card has a Stop that says the Engineer did not start
