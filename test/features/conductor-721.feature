Feature: The light theme stands out from its background
  As a visitor who uses the light theme
  So that I read the page and find its buttons with no effort
  I want each line, button border and hero text to contrast with what is behind it

  @e2e
  Scenario: The lines of the light theme are visible
    Given the light theme
    When the visitor opens a page with cards and dividers
    Then the line color has a contrast of at least 3 to 1 against the page and against a card

  @e2e
  Scenario: An outline button has a border in the color of its text
    Given the light theme and a window that is 390 px wide
    When the visitor opens the landing page
    Then the border of "Read the docs" has the color of its text
    And that border has a contrast of at least 3 to 1 against the picture behind it

  @e2e
  Scenario: The hero reads well while its picture moves
    Given the light theme and a window that is 390 px wide
    When the picture of the hero moves behind the text
    Then the headline has a contrast of at least 3 to 1
    And the subtitle has a contrast of at least 4.5 to 1
    And no letter has a glow
