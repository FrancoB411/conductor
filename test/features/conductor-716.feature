Feature: The intro of the landing page is balanced on a desktop
  As a visitor
  So that I grasp the promise of Conductor at a glance
  I want the title across the top, with the promises beside their picture

  @e2e
  Scenario: A visitor on a desktop sees the promises beside the Lane cards
    Given a browser window that is 1200 px wide
    When the visitor scrolls to the intro
    Then the title "Your agents do the work. Conductor makes sure they..." takes two lines above both columns
    And the three promises and the Lane cards start and end at the same height

  @e2e
  Scenario: A visitor on a phone sees the same page as before
    Given a browser window that is 390 px wide
    When the visitor scrolls to the intro
    Then the title, the three promises and the Lane cards stack in one column
    And the space between them is the same as before
