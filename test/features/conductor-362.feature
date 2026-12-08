Feature: The TechLead keeps its session through compaction
  As the Owner
  So that I chat with one TechLead session for the whole day, and my chat is never archived in the middle of work
  I want the TechLead to keep its session when its context fills, and restart only for a change of model or tool, or on my word

  Scenario: The TechLead's context fills
    Given a TechLead session that runs
    When Claude Code compacts the TechLead's context
    Then the TechLead session still runs
    And the TechLead gets the text of its session start, with its newest hand-off
    And no prompt of the TechLead tells it to restart before its context runs out
