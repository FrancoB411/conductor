Feature: One pinned browser makes the same pictures everywhere

  Scenario: The Engineer makes a baseline locally
    Given a story page with no baseline
    When the Engineer runs the update command in the Nix shell
    Then the new baseline is written on the Engineer's machine
    And CI passes on that baseline with no pixel changed

  Scenario: A changed page fails CI with one line
    Given a page whose picture differs from its baseline
    When CI runs the visual tests
    Then CI fails, and its log names the baseline file and the pixels that differ, and holds no picture

  Scenario: CI keeps the pictures as an artifact
    Given a CI run whose visual test failed
    When the run ends
    Then the run holds an artifact with each new and each differing picture, and its diff
