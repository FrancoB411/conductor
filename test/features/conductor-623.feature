Feature: Conductor needs no file of Dendral-Platform to start an Engineer
  As the Owner
  So that Conductor runs on a machine with no Dendral-Platform clone
  I want Conductor to ship each file that it gives a Card user

  Scenario: An Engineer gets the Gitea MCP header script from Conductor
    Given the workstation has no clone of Dendral-Platform
    When Conductor starts the Engineer of a Card in Build
    Then the Card user's home holds the Gitea MCP header script of Conductor's repo

  Scenario: A session cannot type into the TechLead's tmux pane
    Given an Engineer session runs
    When the Engineer runs tmux send-keys on the target tech-lead
    Then the tool policy refuses the command and names the rule type_into_tech_lead

  Scenario: A push to master gets the pull request hint
    Given an Engineer session runs
    When the Engineer runs git push origin master
    Then the tool policy refuses the command and tells the Engineer to open a pull request

  Scenario: No file of Conductor names Dendral-Platform's scripts folder
    Given the merged master
    When the test greps lib, config, priv and guides
    Then no line names projects/dendral-platform/scripts or zellij
