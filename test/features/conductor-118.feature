Feature: The tests never write into the real token folder
  As the Owner
  So that the TechLead token of the running Conductor holds while Engineers run their tests
  I want the tests to use their own token folder, whatever the shell sets

  Scenario: A local test run with ENGINEER_FOLDER set writes no real token
    Given a shell that sets ENGINEER_FOLDER to a folder with a token folder in it
    When an Engineer runs mix test
    Then no file of that token folder changes
    And the tests write their tokens to the token folder of config/test.exs
