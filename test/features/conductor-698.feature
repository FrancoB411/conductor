Feature: The side menu stays as the Owner left it
  As the Owner
  So that my page keeps its layout and I set it only once
  I want the browser to remember whether the side menu is open or closed

  @e2e
  Scenario: The Owner closes the menu and reloads
    Given the Progress page at 1440 px with its side menu open
    When the Owner closes the side menu and reloads the page
    Then the page loads with its side menu closed
    And the menu does not slide or flash during the load

  @e2e
  Scenario: The choice holds on another page
    Given the Owner closed the side menu on the Progress page
    When the Owner opens the Controls page at 1440 px
    Then the page loads with its side menu closed

  @e2e
  Scenario: The Owner opens the menu again
    Given a side menu that the Owner closed
    When the Owner opens it and reloads the page
    Then the page loads with its side menu open

  @e2e
  Scenario: A phone still loads with a closed menu
    Given the Owner left the side menu open at 1440 px
    When the Progress page loads at 390 px
    Then the page loads with its side menu closed

  @e2e
  Scenario: The browser refuses the storage
    Given a browser that refuses localStorage
    When the Progress page loads at 1440 px
    Then the page loads with its side menu open, as today
