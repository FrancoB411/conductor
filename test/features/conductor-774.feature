Feature: The browser tests do each piece of work once
  As the Owner
  So that a change reaches me sooner
  I want each browser job to make a shared result once

  Scenario: Three test files need the Storybook pictures
    Given three test files that check the Storybook pictures
    When one browser job runs all three
    Then the Storybook pictures run once in that job
    And each of the three files passes only when that one run passed

  @e2e
  Scenario: A story picture changes
    Given one story page that no longer matches its baseline
    When the browser jobs run
    Then each test file that checks the Storybook pictures fails
    And the log names the story page

  @e2e
  Scenario: A test does not look at the moving hero
    Given a test of the start page that checks a link
    When the test opens the start page
    Then the browser asks for reduced motion

  @e2e
  Scenario: A test looks at the moving hero
    Given a test that checks the motion of the hero
    When the test opens the start page
    Then the hero moves
