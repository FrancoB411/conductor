Feature: Conductor shows its landing page at /
  As the Owner
  So that each visitor to Conductor's home URL learns what Conductor does
  I want Conductor to show the Code Conductor landing page at /, not the Phoenix default page

  Scenario: The home URL shows the landing page
    Given Conductor runs
    When the Owner opens /
    Then Conductor answers with status 200
    And the page has the heading "That thing you wanted to build? It's done now."
    And the page has no text of the Phoenix default page

  Scenario: Each stylesheet and script of the page loads
    Given Conductor runs
    When the Owner opens /
    Then each stylesheet, script, image and font that the page names answers with status 200

  Scenario: The page shows no browser console error
    Given Conductor runs
    When the Owner opens / in a browser
    Then the browser console shows no error

  Scenario: The page matches the design at desktop and phone width
    Given Conductor runs
    When the Owner opens / at 1440 px wide and at 390 px wide
    Then each screenshot shows the sections of the design in its order, with its look
