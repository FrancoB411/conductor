Feature: One API, where the Authenticator proves each caller
  As the Owner
  So that every way into Conductor is in one place, and each caller acts only as who it is
  I want every Command, Query and webhook to enter through the API, proven and then authorized

  Scenario: Each Role gets its own Scope
    Given the Owner's login with no token, the TechLead with its token, and the Engineer of Card A with its token
    When each one sends the Query "who am I" to the API
    Then each reply names its own Account and Role, and the Engineer's reply names Card A

  Scenario: The Authenticator refuses a caller it cannot prove
    Given a request with no token, an expired token, a token of the other kind, or a token whose Card does not match the caller's Linux user
    When the request reaches the API
    Then the API answers 401 with the reason, and no Command, Query or Sensor receives it

  Scenario: The Authorizer stays the gate
    Given the Engineer of Card A with its own token
    When it sends a Query for Card B, or a Command its Role may not send
    Then the API answers 403, and the reply names the action and the Role

  Scenario: A webhook from Gitea starts a read at once
    Given Gitea sends the webhook of a Board move with Conductor's webhook secret
    When the API receives it
    Then the Board Sensor reads that Card at once, and the CommandPicker gets its Event with no wait for a timer
    And a webhook with a wrong secret gets 401, and no Sensor reads

  Scenario: No request is dropped in silence
    Given a proven request that the API takes but cannot route, or whose receiver takes no action
    When the API answers
    Then the reply names what happened and why, and the API never answers 200 for a request that did nothing
