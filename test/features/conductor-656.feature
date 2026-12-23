Feature: The landing page says what Conductor does that an agent alone cannot
  As the Owner
  So that a visitor sees in one scroll why their agents need Conductor
  I want the landing page to follow the approved mockup and to keep everything that the live page already does

  @e2e
  Scenario: A visitor reads the promise and its three parts
    Given a visitor on the landing page
    When the visitor scrolls past the hero
    Then a heading reads "Your agents do the work. Conductor makes sure they..."
    And three links under it read "Finish the job", "Your way" and "Without breaking everything"
    And each link leads to the section of the same name, in the same order

  @e2e
  Scenario: The pictures move
    Given a browser that allows motion
    When the visitor reaches the Lane cards and the steps
    Then the pill of the front Lane card changes from Working to CI, Queued, Merging and Merged
    And the next Lane card shows as the front one slides away
    And each old step gets a line through it, in the accent green

  @e2e
  Scenario: The browser asks for reduced motion
    Given a browser that asks for reduced motion
    When the visitor opens the landing page
    Then no Lane card moves
    And each old step already has its line, and each new step is readable

  @e2e
  Scenario: The visitor switches the theme
    Given a visitor on the landing page
    When the visitor presses the theme switch
    Then every section and every picture changes between light and dark
    And each text past the hero has a contrast of at least 4.5 to 1 with what lies behind it

  @e2e
  Scenario: The page fits a phone
    Given a screen 390 px wide
    When the visitor scrolls the whole page
    Then the page has no sideways scroll
