Feature: The TechLead sends Conductor's Commands as tools of its session
  As the Owner
  So that the TechLead runs Checks again, restarts Engineers and files Cards with no token in its prompt
  I want the AI Session Adapter to give the TechLead Conductor's Commands and Queries as MCP tools

  Scenario: The TechLead runs a Check again
    Given a TechLead session that Conductor started
    When it calls the tool run_check_again for a Card in Review and CodeReviewPassed
    Then the API authenticates the TechLead and runs the Check again

  Scenario: The TechLead restarts an Engineer
    Given a TechLead session that Conductor started
    When it calls the tool restart_engineer for a Card in Build
    Then Conductor restarts that Engineer

  Scenario: The TechLead puts a new Card in Draft
    Given a TechLead session that Conductor started
    And a Card that is on no board
    When the TechLead calls the tool put_in_draft for it
    Then the Card is in Draft on its board

  Scenario: The token never shows
    Given a TechLead session that Conductor started
    When it calls any Conductor tool
    Then no command, tool output or log holds the token
    And a command that names the token folder is still refused

  Scenario: A token holds after a start by hand
    Given an Engineer that runs with a token that Conductor signed
    When Conductor is stopped and started by hand
    Then the Engineer's next hook passes the Authenticator

  Scenario: The TechLead keeps the production rules
    Given a TechLead session that Conductor started
    When it runs terraform apply or reads an .envrc file
    Then the tool policy refuses it
