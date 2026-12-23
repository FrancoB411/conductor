Feature: Conductor names its own version
  As a user of Conductor
  So that I know which release I read about
  I want the version in the Docs to be the version of the release

  Scenario: The Docs show the next release
    Given the newest release tag is v0.2.0
    When a reader opens the Docs of master
    Then they show the version 0.2.1

  Scenario: A release forgets the version
    Given the version in mix.exs is not newer than the newest release tag
    And the commit of master is not the commit of that tag
    When CI runs the version test
    Then the test fails and names both versions
