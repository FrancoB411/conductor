Feature: The favicons show in the live app
  Scenario: A page links digested icon files
    Given the app runs with digested static files, as in prod
    When the Owner opens a page
    Then each icon link of the page loads its icon file with 200
