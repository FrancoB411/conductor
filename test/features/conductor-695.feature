Feature: Conductor alerts Franco only when Franco must act
  As the Owner
  So that I trust each alert and lose no attention to a Card that others move
  I want each Stop to name the Actor who can end it

  Scenario: The Engineer writes the mark itself and asks a question
    Given an Engineer whose code review failed
    And its comment on the Card starts with "<!-- from=engineer -->" and then "Question:"
    When the Engineer ends its turn
    Then the Card waits on the TechLead with the Cause "tech-lead-decision"
    And the Card never shows "conductor-error"

  Scenario: A Card waits on another Card
    Given a Card in Draft whose blocker waits on the Owner's move
    When the time budget of its "blocked" Stop passes
    Then Conductor sends the Owner no alert for the blocked Card
    And the Stop still names the blocker and who moves it

  Scenario: A blocker is in no column of the Board
    Given a Card in Draft whose blocker is in no column of the Board
    When the time budget of its "blocked" Stop passes
    Then the Stop names the TechLead as the Actor who acts
    And Conductor sends the Owner no alert

  Scenario: A CI job waits for a free runner
    Given a pull request whose required check waits for a free runner
    When the time of "No CI started after" passes
    Then the Card shows "waiting on CI"
    And no Stop says "No CI started"
