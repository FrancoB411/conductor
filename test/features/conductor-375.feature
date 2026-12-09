Feature: The public site
  @e2e
  Scenario: A visitor goes from the landing page to the Docs
    Given the site is built from the repo
    When the visitor opens / and presses Docs
    Then /docs/ opens the README page of the Docs

  Scenario: A visitor goes from the landing page to GitHub
    Given the site is built from the repo
    When the visitor opens / and presses GitHub
    Then the link goes to the GitHub repo of Conductor in a new tab

  Scenario: The site holds no route to the app
    Given the site is built from the repo
    When the visitor opens /progress or /controls
    Then the site answers 404
