Feature: The Controls page reads through the API and listens through the EventBus
  As the Owner
  So that every page reads Conductor's state by one path that the Authorizer checks
  I want the Controls page to read through a Query and to subscribe through the EventBus

  Scenario: The Owner opens the Controls page
    Given saved Settings with an Engineer limit of 3
    When the Owner opens /controls
    Then the page shows the Engineer limit 3, which the controls Query gave

  Scenario: A pass of the Build queue
    Given the Controls page is open
    When the EventBus delivers a BuildQueue Event or a LimitChanged Event
    Then the page reads the controls Query again and shows the new counts and limit

  Scenario: The StateKeeper does not answer
    Given the StateKeeper does not answer
    When the page reads the controls Query
    Then the page shows the notice that Conductor could not read the Settings
