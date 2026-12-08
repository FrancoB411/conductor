Feature: make start opens the start page
  As the Owner
  So that I find each page of Conductor with no path to remember
  I want make start to open a start page that links to each page, and no page to link to a page that does not exist

  Scenario: The Owner starts Conductor
    Given Conductor does not run
    When the Owner runs make start
    Then the browser opens the start page of Conductor
    And the start page links to the Progress page, the Controls page and the Docs

  Scenario: The Owner opens the Docs
    Given the Owner is on the start page
    When the Owner follows the Docs link
    Then the Docs page loads in a new browser tab
    And the start page stays open in its own tab

  Scenario: The side menu links only to pages that exist
    Given the Owner is on the Progress page
    When the Owner opens the side menu
    Then the menu shows Progress, Controls and Docs
    And each link of the menu loads a page

  Scenario: The logo leads back to the start page
    Given the Owner is on the Progress page
    When the Owner clicks the Conductor logo
    Then the start page loads
    And the Owner can go back to the Progress page and the Controls page from it

  @e2e
  Scenario: The side menu loads closed and opens on the icon
    Given the Owner opens the start page
    Then the side menu is closed, and nothing moves at page load
    When the Owner presses the side-panel icon
    Then the side menu slides in from the left

  @e2e
  Scenario: A big card opens its page with the side menu open
    Given the Owner is on the start page
    When the Owner presses the Progress card
    Then the Progress page loads with the side menu open
    And the side menu does not slide in
