Feature: The build keeps every permission in the one policy
  As the Owner
  So that each permission of Conductor lives in one place and each action has one
  I want the build to fail on a permission outside the policy and on an action that the policy does not name

  Scenario: A Command with no permission
    Given a new Command whose name is no action of the policy
    When CI runs the tests
    Then the build fails and names the Command and the policy file

  Scenario: A refusal made outside the policy
    Given a module of the API that answers {:error, :unauthorized} by itself
    When CI runs the tests
    Then the build fails and names the module and the line

  Scenario: The guide names the real checks
    Given ui-and-operations.md at master after the merge
    When a reader opens section 5
    Then each of the three guards names the check that keeps it
