Feature: Conductor adds no new shell script
  As the Owner
  So that Conductor never grows unmaintainable shell scripts
  I want the build to fail on a shell script that is not on my list

  Scenario: A new shell script fails the build
    Given a pull request that adds scripts/new-step.sh
    And the script is not on the allowed list
    When CI runs
    Then the build fails and names the script and the allowed list

  Scenario: A listed script passes
    Given a script that the Owner put on the allowed list
    When CI runs
    Then the check passes

  Scenario: The share of the cores of conductor#456 needs no shell script
    Given this clone, whose config gives each Engineer its share of the cores
    When CI runs
    Then the check passes, and no shell script sets ERL_FLAGS
