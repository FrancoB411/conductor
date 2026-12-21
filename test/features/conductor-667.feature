Feature: Calm milestone bars
  As the Owner
  So that the bars do not strain my eyes and a shipped milestone never looks active
  I want thin open bars at 80% of their color, and dark muted green bars for shipped milestones

  Scenario: An open milestone
    Given the Milestones panel shows a milestone with done and running Cards
    When the Owner reads it in the dark theme
    Then its bar is 4 px high
    And its done part is #a7e791 and its running part is #7dd3fc, each at 80% opacity

  Scenario: A shipped milestone
    Given the Shipped panel shows a milestone that shipped
    When the Owner reads it
    Then its bar is 4 px high and its done part is #507647 in the dark theme and #6c8d62 in the light theme, at full opacity
    And its name is dimmed

  Scenario: The light theme
    Given the light theme
    When the Owner reads an open milestone
    Then its done part is #307723 and its running part is #0369a1, each at 80% opacity

  Scenario: Every bar color passes the contrast floor
    Given each bar color of both themes, at its opacity, over the track
    When the contrast test computes its ratio against the track and the panel
    Then each ratio is at least 3:1
