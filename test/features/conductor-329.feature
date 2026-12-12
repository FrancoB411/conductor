Feature: The to-do list reads at a glance
  As the Owner
  So that I see each item that waits on the TechLead apart
  I want each item of the to-do list numbered, on its own lines, with a blank line between items

  Scenario: A list of two items
    Given one Stop of conductor#322 on ci-running with 25 min left, which Conductor does not type alone
    And one new Stop of Dendral-Platform#716 on conductor-error with 30 min left
    When Conductor types the to-do list into the TechLead's session
    Then the session gets one prompt with the lines "TODO LIST", the fingerprint, the time and "2 items."
    And item "1." starts with "NEW conductor#322 waiting on CI (ci-running), 25 min left:" and its text is on the next line
    And item "2." starts with "NEW Dendral-Platform#716"
    And a blank line comes between the items
    And the prompt ends with "Each item waits on you, and NEW marks an item that you did not read yet."

  Scenario: Conductor still reads the fingerprint of a list
    Given the TechLead's session got a list in the new form
    When the hook reads the prompt
    Then Conductor reads the fingerprint of that list
