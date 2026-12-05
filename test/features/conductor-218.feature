Feature: A module that only holds a list needs no Credo exception
  As the Owner
  So that a new Command costs no exception and no decision record
  I want one pattern to exempt every module whose only job is to hold a list, and the limit of 10 to stay for all other modules

  Scenario: A new list module passes with no new exception
    Given a module whose only job is to hold a list of more than 10 modules
    And it matches the one pattern
    When Credo runs
    Then the build passes, and .credo.exs has no new file name

  Scenario: A working module over the limit still fails
    Given a module with more than 10 dependencies that does not match the pattern
    When Credo runs
    Then the build fails and names the module and its number of dependencies
