Feature: The landing page is legible and themed like the other pages
  As the Owner
  So that each visitor reads the landing page in the theme of their system or of their choice
  I want the landing page to have the theme switch, a legible subtitle, a heading that states its promise and a tools section with no icons

  @e2e
  Scenario: A visitor switches the theme on the landing page
    Given a visitor on the landing page
    When the visitor presses the theme switch
    Then the landing page changes between light and dark

  @e2e
  Scenario: A new visitor gets the system theme
    Given a visitor who chose no theme
    And the system theme is dark
    When the visitor opens any page of Conductor
    Then the page shows the dark theme

  @e2e
  Scenario: The subtitle reads in light mode
    Given the light theme
    When a visitor opens the landing page
    Then the subtitle under the headline has a contrast of at least 4.5 to 1 with what lies behind it

  @e2e
  Scenario: The tools section shows no icons
    Given a visitor on the landing page
    When the visitor scrolls to "Use the Tools You Already Love"
    Then no row of the section shows an icon
    And nothing in the section moves

  @e2e
  Scenario: A heading under the hero states the promise
    Given a visitor on the landing page
    When the visitor scrolls past the hero
    Then a heading reads "Conductor makes your AI agents finish the job the way you asked."
    And it comes before the section "The Agent Stopped at 12:56 AM..."
