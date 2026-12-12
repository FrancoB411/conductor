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
    And a click on a strip brings that card to the top with its title, now line, description and PR link

  Scenario: The dependency tray of a Card with many dependents
    Given the top card has 4 done Cards it waits on and 16 Cards that wait on it
    When the Owner opens the story of the tray
    Then the milestone bar runs along the tray's top edge, the name left and "14 of 93 closed · 6 running" right
    And the side with more than 5 Cards shows them compact, with squared arrows from each Card to the Card that waits on it

  Scenario: No Engineer runs
    Given no Engineer runs
    When the Owner opens the story of the empty panel
    Then it shows "No cards in development"
