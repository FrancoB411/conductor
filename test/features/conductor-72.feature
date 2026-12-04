Feature: Each command passes the tool policy
  As the Owner
  So that a refused command always names the tool that does the job, and I lift a refusal in plain words
  I want each command of the TechLead and an Engineer checked by the Authorizer policy before it runs

  Scenario: A refused command names its tool
    Given a deny rule for git push to master with a use line
    When an Engineer runs git push origin master
    Then the command does not run and the Engineer reads the use line

  Scenario: A command that no rule refuses runs
    Given no deny rule names the command
    When an Engineer runs it
    Then it runs

  Scenario: A broken hook still refuses
    Given the API does not answer in 2 seconds
    When an Engineer runs a command that a deny rule refuses
    Then the AI Coding Tool's own settings refuse it

  Scenario: The Owner lifts one refusal with a grant
    Given the Owner sends the grant "the tech lead may push the vault to master once"
    When the TechLead pushes the vault to master
    Then the push runs, the StateKeeper records the use, and the next push is refused

  Scenario: Only the Owner grants
    Given an Engineer sends a grant
    When the Authorizer checks it
    Then the Authorizer refuses it

  Scenario: Only the Owner's word removes the Irreversible label
    Given a Card with the label Irreversible
    When the TechLead or an Engineer removes the label with no grant from the Owner
    Then the command does not run, and the use line says that only the Owner removes it
    And when the Owner writes "remove Irreversible from <Card>" in the TechLead's chat, the TechLead removes it once

  Scenario: The Owner grants by a line in the TechLead's chat
    Given the Owner types a grant line in the TechLead's chat
    When the TechLead's UserPromptSubmit hook sends the line to the API
    Then the Authorizer records the grant as the Owner's, with the Owner's line as written
    And a line that another session or a subagent sends into the chat grants nothing
