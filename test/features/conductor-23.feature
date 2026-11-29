Feature: The build stops code that makes the design harder to read
  As the Owner
  So that each pull request I review keeps one clear design
  I want the build to fail on copied code and on a module with too many jobs, and to list the code nothing calls

  Scenario: Copied code fails the build
    Given a pull request that adds a block of code that is the same as a block in another module
    When the Engineer runs mix precommit
    Then the build fails and names both places

  Scenario: A module with too many jobs fails the build
    Given a pull request that makes a module in lib/conductor/ depend on more than 10 other modules
    When the Engineer runs mix precommit
    Then the build fails and names the module and its number of dependencies

  Scenario: Code that nothing calls is listed
    Given a public function in lib/ that no module in lib/ calls
    When the Engineer runs mix compile
    Then the build shows a warning that names the function and its file and line
