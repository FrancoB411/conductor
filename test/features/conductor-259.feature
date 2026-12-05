Feature: The settings rules of card 115 stay true
  As the Owner
  So that the open-source Conductor holds no hidden setting and no private name
  I want the build to fail on each break of the settings rules

  Scenario: Only the start-up code reads the OS env
    Given a module in lib/ that calls System.get_env, System.fetch_env or System.put_env
    And the module is not on the list of start-up modules
    When the architecture check runs
    Then the check fails and names the module and the line

  Scenario: No identity has a literal value in code or config
    Given config/config.exs, config/runtime.exs or a module in lib/ gives a literal value to the Git host URL, its organization, its project, the Engineer repo base or the Owner
    When the architecture check runs
    Then the check fails and names the file, the line and the setting

  Scenario: The test stand-ins stay in the tests
    Given config/test.exs gives stand-in identities to the tests
    When the architecture check runs
    Then the check passes

  Scenario: Core reads no app config at run time
    Given a module in lib/conductor/core/ calls Application.get_env, Application.fetch_env or Application.fetch_env!
    When the architecture check runs
    Then the check fails and names the module and the line
