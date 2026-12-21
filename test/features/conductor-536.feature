Feature: Each rule of the Stops has one home
  As the Owner
  So that a change to one rule never leaves a stale copy that causes a bug
  I want each rule of the Stops in one place, with the same Stops as before

  Scenario: A Command hangs
    Given a Command of the Card that Oban runs for longer than the acting budget
    When a Clock Fact comes
    Then the Card has a conductor-error Stop from the end of the acting budget

  Scenario: A Card waits on Conductor's next Command too long
    Given a Card that no Rule names, and no Command of it for longer than the acting budget
    When a Clock Fact comes
    Then the Card has a conductor-error Stop from the end of the acting budget

  Scenario: An Engineer asks in a dialog
    Given an Engineer whose newest hook opens a permission dialog
    When a Clock Fact comes
    Then the Card's Stop has the Cause owner-decision

  Scenario: A permission notice follows a question of the Engineer
    Given an Engineer that asks the Owner a question, with an open owner-decision Stop
    When the Engineer's session sends a permission_prompt notice 6 s later
    Then the Card keeps its one owner-decision Stop, from the question

  Scenario: CI ends the wait
    Given a Card with an open ci-running Stop, and an Engineer that sent a hook after the Stop began
    When CI ends green
    Then the StopRecorder records the ender ci

  Scenario: A pull request stays unlinked
    Given a Card in Build with an open pull-request-unlinked Stop
    When 30 minutes pass
    Then Conductor saves a Delay on the TechLead's to-do list, and no Delay email goes to the Owner

  Scenario: The to-do list shows the words of each Cause
    Given an open ci-running Stop
    When the TechLead reads the to-do list
    Then the item says "waiting on CI", as before

  Scenario: A Wait that the TechLead did not see
    Given a Wait that no read list holds 10 minutes after it joined the TechLead's to-do list
    When the Owner reads the Owner's to-do list
    Then the item says "not seen by the TechLead", and it is no Stop
