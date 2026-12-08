Feature: Each page shows the Conductor favicon
  Scenario: The Owner opens a page
    Given Conductor runs
    When the Owner opens the start page, the Progress page, the Controls page or the landing page
    Then the page links the Conductor favicon
    And the icon file loads

  @e2e
  Scenario: The browser is in light mode
    Given the browser prefers the light color scheme
    When the Owner opens any page
    Then the tab shows the light version of the icon
