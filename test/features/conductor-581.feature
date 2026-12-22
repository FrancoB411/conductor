Feature: The StateKeeper computes today's Performance by the hour
  As the Owner
  So that I see how fast and how reliably Conductor works today, while I can still act
  I want six measures that work, hour by hour, computed when I read them

  Scenario: The Owner sees the Cards merged in each hour
    Given Gitea merged the pull requests of Cards A and B between 9:00 and 10:00 today, and of Card C at 10:20
    When the Owner opens the Progress page at 10:30
    Then "Cards merged per hour" shows 2 at 9 AM and 1 at 10 AM

  Scenario: The time from Build to merge starts at the Engineer's start
    Given the TechLead moved Card A into Build at 8:00 today, A's Engineer started at 8:30, and Gitea merged A at 9:30
    When the Owner opens the Progress page
    Then "Build to merge" at 9 AM shows 1 h

  Scenario: A Card that the Owner dragged into Build starts at its Engineer's start
    Given the Owner dragged Card B into Build, so the Action log has no move_into_build entry of B
    And Conductor started B's Engineer at 8:10, and Gitea merged B at 9:10
    When the Owner opens the Progress page
    Then "Build to merge" counts B from 8:10

  Scenario: Master goes red after a merge
    Given Cards A and B merged today, and the merge commit of A on master has a red status
    When the Measures Sensor reads today and the Owner opens the Progress page
    Then "Change failure rate" shows 50%, off its goal of under 15%

  Scenario: The Owner sees each Delay in its hour
    Given a Stop of Card D that waits on the Owner passed the time budget of its Cause at 11:15 today
    When the Owner opens the Progress page
    Then "Delays" shows 1 at 11 AM, off its goal of 0

  Scenario: The Owner sees the slowest CI rounds
    Given ten Cards merged today, and their 11 CI rounds took 5 to 50 minutes
    When the Owner opens the Progress page
    Then "Minutes per CI round" shows the 90th percentile of the 11 rounds

  Scenario: The Owner sees the messages per Card
    Given the Owner typed 4 lines in the TechLead chat today, and 2 Cards merged today
    When the Owner opens the Progress page
    Then "Owner messages per Card" shows 2, off its goal of under 1

  Scenario: The tray shows only the nine measures
    Given Gitea merged the pull requests of Cards A and B today
    When the Owner opens the Progress page
    Then the tray shows six measures of the group Speed and three of the group Reliability
    And it shows no Owner touches, Owner moves, Owner merges, time to restore, tokens per card or deploy frequency

  Scenario: A measure with no data is not measured
    Given no Card merged today
    When the Owner opens the Progress page
    Then "Build to merge" shows "not measured", not 0
