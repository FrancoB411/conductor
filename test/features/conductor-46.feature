Feature: Conductor shows its landing page at /landing
  As the Owner
  So that each visitor to Conductor's home URL learns what Conductor does
  I want Conductor to show the Code Conductor landing page at /landing (/ until conductor#363), not the Phoenix default page

  Scenario: The home URL shows the landing page
    Given Conductor runs
    When the Owner opens /landing
    Then Conductor answers with status 200
    And the page has the heading "That thing you wanted built? It's done now."
    And the page has no text of the Phoenix default page

  Scenario: Each stylesheet and script of the page loads
    Given Conductor runs
    When the Owner opens /landing
    Then each stylesheet, script, image and font that the page names answers with status 200

  @e2e
  Scenario: The page shows no browser console error
    Given Conductor runs
    When the Owner opens /landing in a browser
    Then the browser console shows no error

  @e2e
  Scenario: The page matches the design at desktop and phone width
    Given Conductor runs
    When the Owner opens /landing at 1440 px wide and at 390 px wide
    Then each screenshot shows the sections of the design in its order, with its look

  @e2e
  Scenario: The still image fades into the animation
    Given a browser that allows motion
    When the Owner opens /landing
    Then the hero first shows hero-threshold.webp
    And the animation fades in over the still image once its first frame is drawn, with no jump

  @e2e
  Scenario: Nothing flashes while the page loads
    Given a slow network
    When the Owner opens /landing
    Then the first paint already has the page's theme, colors and fonts, or only the Conductor icon in the middle of the screen
    And no frame shows unstyled text, a fallback font, a light flash on the dark theme or a layout jump
