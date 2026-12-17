Feature: The tray always matches the card on top
  As Franco
  So that the Progress page shows the truth
  I want the tray under the top card to name that card's milestone

  Scenario: The page reconnects after a press
    Given Franco pressed alton-atland-site#30 to bring it on top
    When the page's socket reconnects
    Then alton-atland-site#30 stays on top
    And its tray names milestone 1, "Alton Atland Films: first submission fees"

  Scenario: The card on top ends
    Given the card on top leaves the stack
    When the page updates
    Then the next card comes on top in the browser and on the server, and the tray names its milestone

  @e2e
  Scenario: The browser shows the card of the tray after a reconnect
    Given Franco opens the Progress page in a real browser at 1440 and 390 px wide
    When Franco presses alton-atland-site#30, and the page's socket reconnects, and then the page loads again
    Then each time the one card with data-top and the tray name alton-atland-site#30 and milestone 1
