Feature: Conductor gets every setting of .env.example
  As the Owner
  So that a setting that I put in .env reaches Conductor
  I want make start to pass every name of .env.example that has a value

  Scenario: A setting of .env.example reaches the new session
    Given .env.example names ACTIVEPIECES_ALERT_URL
    And the env of make start sets ACTIVEPIECES_ALERT_URL
    When the start writes the env file of the new session
    Then the env file holds ACTIVEPIECES_ALERT_URL

  Scenario: A name that is not in .env.example does not pass
    Given the env of make start sets OTHER_NAME
    And .env.example does not name OTHER_NAME
    When the start writes the env file of the new session
    Then the env file does not hold OTHER_NAME
