Feature: The public README and the license
  As the Owner
  So that a stranger who opens the repo learns why Conductor exists, what it does and how to start it
  I want a short public README that links to the Docs for each detail, and an MIT license

  Scenario: The README is the approved text
    Given the approved README text of this Card
    When a reader opens README.md
    Then it is exactly that text

  Scenario: No detail is lost
    Given each detail that the old README held
    When the README drops it
    Then the Docs or AGENTS.md still state it, and the Docs page that the README links holds the full start steps

  Scenario: The license
    Given the copyright line of this Card
    When a reader opens LICENSE
    Then it is the MIT license text with that copyright line
