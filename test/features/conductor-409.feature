Feature: The ToolPolicy reads a written set of shell shapes

  Scenario: Each forbidden command in a known shape is refused
    Given a forbidden command of a text rule, wrapped in any shape of the grammar
    When the ToolPolicy reads the call
    Then it refuses the call with the rule's reason

  Scenario: A command that hides its words is refused
    Given a forbidden word inside eval, bash -c, sh -c, $(...), backticks or base64 -d
    When the ToolPolicy reads the call
    Then it refuses the call, and its use line names the plain form

  Scenario: Near misses still pass
    Given an allowed command in any shape of the grammar, such as a push to the Card's branch
    When the ToolPolicy reads the call
    Then it lets the call pass
