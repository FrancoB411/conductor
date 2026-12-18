Feature: SpecValid stops a Card with no Reuse answers
  As the Owner
  So that each design answers the reuse rule before an Engineer starts
  I want SpecValid to require the Reuse line of the Audit

  Scenario: A Card with no Reuse line stays in Draft
    Given a Card whose Audit section has no line that starts with "Reuse:"
    When the Owner moves the Card into Build
    Then the Card stays in Draft, and its spec-invalid Stop names the missing Reuse line

  Scenario: A Card with a Reuse line passes
    Given a Card whose Audit section starts with a Reuse line that answers "None: the plan adds no new module, table, Command, Check, Cause or Stage."
    When the Owner moves the Card into Build
    Then SpecValid passes the Card
