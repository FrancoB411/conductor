Feature: A returning visitor sees the new page with its own styles
  As the Owner
  So that each release looks right to a visitor who was here before
  I want the public site to give a changed style sheet or script a new address

  Scenario: A release changes the style sheet
    Given a browser holds the page and the style sheet of the last release
    When the browser opens the page of a release with a changed style sheet
    Then the page links the style sheet at an address that the browser does not hold
    And that address answers with the new style sheet

  Scenario: A release changes no style and no script
    Given a browser holds the page and the assets of the last release
    When the browser opens the page of a release with the same assets
    Then the page links each asset at the same address as before
