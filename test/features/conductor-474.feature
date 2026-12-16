Feature: A change to the decision core comes with its law
  As Franco
  So that no rule of the Card lifecycle breaks unnoticed, whatever the coverage says
  I want CI to fail a change of the decision core that adds or changes no law

  Scenario: A core change with no law
    Given a pull request that changes lib/conductor/core/stops.ex and no file of test/laws/
    When CI runs
    Then the job laws fails and names the core file and "add or change a law"

  Scenario: A core change with its law
    Given a pull request that changes the CommandPicker and a law of test/laws/
    When CI runs
    Then the job laws runs the laws and the Lean proofs, and passes when they hold

  Scenario: Code Lynx cannot translate
    Given a pull request whose core change Lynx cannot translate
    When CI runs
    Then the property law is still required, and the PR text names the code with no proof
