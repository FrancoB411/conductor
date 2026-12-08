Feature: The Docs open on their start page
  Scenario: The Owner opens the Docs
    Given the Docs are built from the repo
    When the Owner opens /docs/index.html
    Then the README page loads
    And each link of that page to another Docs page loads
