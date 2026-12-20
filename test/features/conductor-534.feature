Feature: The StateKeeper keeps each Wait that the TechLead read across a restart
  As the Owner
  So that the TechLead's list marks only the new Waits as NEW, also after a Deploy
  I want the StateKeeper to record each read Wait by its key

  Scenario: A restart keeps the Waits that the TechLead read
    Given the TechLead read a list with 3 Waits
    And a new Wait joined the list during a restart
    When Conductor types the list after the restart
    Then the list shows NEW before the new Wait only

  Scenario: A Wait whose key no read row holds stays unread
    Given the TechLead read a list with 1 Wait
    And 2 new Waits joined the list during a restart
    When Conductor types the list after the restart
    Then the list shows NEW before the 2 new Waits only

  Scenario: The TechLead's turn records the key of each Wait that needs action
    Given Conductor typed a list with 2 Waits that need the TechLead to act, and 1 quiet ci-running Wait
    When the TechLead's turn of that list starts and ends
    Then the StateKeeper writes one read_to_do row with the list's fingerprint and the keys of the 2 Waits only

  Scenario: A quiet Wait that needs action after a restart reaches the TechLead
    Given the TechLead read a list with 1 quiet ci-running Wait
    And Conductor restarts
    When "No CI started after" passes for that Wait
    Then Conductor types the list with NEW before that Wait
