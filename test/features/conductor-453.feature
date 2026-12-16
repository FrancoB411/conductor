Feature: The Engineers panel components in Storybook

  Scenario: The status pill
    Given the status table of the approved mockup
    When the Owner opens the story of the status pill
    Then it shows one pill per state of the mockup's table, each the same width, its text left-aligned
    And the colors follow the five kinds: moving, waiting on a machine, waiting on a person, something broke, not running

  Scenario: The stacked Lane cards
    Given four Engineers run, one of them Delayed and one past its ETA
    When the Owner opens the story of the Lane stack
    Then the strips line up in columns: number, title preview, total time right-aligned with the ETA, pill
    And the Delayed card's ETA is red and the late card's ETA is amber
    And a click on a strip brings that card to the top with its title and PR link

  Scenario: No Engineer runs
    Given no Engineer runs
    When the Owner opens the story of the empty panel
    Then it shows "No cards in development"

  Scenario: Each part has its story page with each of its states
    Given the table of the parts of the Engineers panel and the Milestones panel
    When the Owner opens the story page of each part
    Then each page draws each state that the table names, and no other
