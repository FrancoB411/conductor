Feature: The landing page uses the Owner's words
  As the Owner
  So that a visitor understands each promise at the first read
  I want the text of the landing page to use my words

  @e2e
  Scenario: A visitor reads the promises
    Given a visitor on the landing page
    When the visitor reads the hero, the promise and its three sections
    Then the hero says "Leave your agents working. Come back to live code."
    And a heading reads "Your agents do the work. Conductor makes sure they..."
    And the page says "It watches from outside, wakes the agent up, and gets it back on track."
    And the page says "It takes each task all the way to live code."
    And the page says "You told the agent twice."
    And the page says "Conductor enforces your rules. It checks each command the agent calls, and refuses the ones that break your rules."
    And the page says "Your decisions outlast the agent. Conductor has each pull request reviewed against your written rules before it merges. So the next agent follows them too."
    And the page says "Every agent gets its own Linux user and its own copy of your repo. So your agent stays contained and out of your sensitive files."
    And the page says "Run many agents at once. Conductor makes sure each one works only on its own Card."
    And the page does not say "The agent can't talk its way past."

  @e2e
  Scenario: A visitor reads how easy it is
    Given a visitor on the landing page
    When the visitor reads the section "It's easy to use"
    Then the steps come first, with no heading "Start"
    And the crossed-out step "Review the pull request." has the new step "Do nothing."
    And its text says "Conductor's agent reviewer checks the pull request against the Card and your rules and merges it."
    And the heading beside the graph says "See everything"
    And the heading beside the list of tools says "Make it yours"

  @e2e
  Scenario: A visitor wants to learn more
    Given a visitor on the landing page
    When the visitor clicks "Learn more"
    Then the page scrolls to "Your agents do the work."
    And the header does not cover that heading
