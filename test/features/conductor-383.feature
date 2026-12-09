Feature: The side menu on every app page
  As the Owner
  So that I reach each page from any page, at any width
  I want the side-panel icon on every page, and the side menu to slide in and out smoothly at each width

  @e2e
  Scenario: The Owner closes the side menu on a wide screen
    Given the Owner opens Progress at 1440 px wide
    When the Owner presses the side-panel icon
    Then the side menu slides out to the left and the page uses the full width
    And the icon shows the menu as closed

  @e2e
  Scenario: The Owner opens it again
    Given the Owner closed the side menu on Progress at 1440 px wide
    When the Owner presses the side-panel icon
    Then the side menu slides in from the left

  @e2e
  Scenario: The menu slides both ways on a phone
    Given the Owner opens Controls at 390 px wide
    When the Owner opens and then closes the side menu
    Then the menu slides in, and then slides out, with no jump

  @e2e
  Scenario: The icon shows on each page, and the slide is smooth
    Given the Owner opens the start page, Progress and Controls at 1440 and 390 px wide
    Then each page shows the side-panel icon
    And the side menu animates only transform and opacity, for at most 250 ms
    And the side menu slides with no long task and no layout
    And the side menu does not move when the browser asks for reduced motion
