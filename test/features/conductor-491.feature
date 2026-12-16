Feature: Conductor's Commands write their result as a Fact, and an unread Fact is unknown
  As the Owner
  So that I trust every Stop and every column that Conductor shows
  I want each Stop and each column to come from the newest known Facts, and never from a Fact that nobody read

  Scenario: A merge that Conductor ran gives no merge-not-run Stop
    Given a Card in Review with green CI, and its merge budget runs out at 17:06:51
    When Conductor merges its pull request at 17:06:50, before the GitHost Sensor reads the pull request again
    Then the StateKeeper holds the pull request as merged
    And no merge-not-run Stop starts, and the Owner gets no Delay alert

  Scenario: A move by Conductor shows in the card query at once
    Given a Card in Review whose code review failed
    When Conductor moves the Card back to Build
    Then the card query gives the column Build

  Scenario: A Card that the TechLead puts in Draft shows its column
    Given a Card on no column of the Board
    When the TechLead puts the Card in Draft
    Then the card query gives the column Draft

  Scenario: An unread Build queue starts no Stop
    Given Conductor starts after a deploy, and no Build queue came yet
    When the first Clock Fact comes
    Then no Card in Build gets a no-reason Stop

  Scenario: A required-checks Fact of an older commit is unknown
    Given an Engineer updated the branch of its pull request, and the required-checks Fact still names the old head
    When the Clock Fact comes
    Then the Card gets no Stop that says "nothing to wait on"
