Feature: The TechLead's chat stays quiet while nothing needs action
  As the Owner
  So that my chat with the TechLead stays on our topic
  I want Conductor to type the to-do list only when a new item needs the TechLead to act

  Scenario: CI runs
    Given the TechLead's to-do list is empty
    When conductor#900 gets a ci-running Stop with the Engineer's report
    Then Conductor types nothing into the TechLead's session
    And to_do lists the item

  Scenario: A guard refuses a call
    Given the TechLead's to-do list is empty
    When conductor#900 gets a guard-refused Stop
    Then Conductor types the to-do list into the TechLead's session

  Scenario: A quiet item turns into one that needs action
    Given conductor#900 waits on CI
    When its CI turns red
    Then Conductor types the to-do list once
