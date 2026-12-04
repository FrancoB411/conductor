Feature: Conductor records each Stop of a Card with its Cause
  As the Owner
  So that I fix first the Cause that costs the most time, from data and not from a guess
  I want Conductor to record each Stop of a Card with its Cause, its start, its end and who ended it

  Scenario: A Stop on an Owner's decision is recorded with its Cause and its end
    Given the Engineer of a Card ends its turn with a question to the Owner
    When the Owner answers 9 hours later and the Engineer starts a new turn
    Then Conductor has one Stop for that Card and Engineer, with its start, end and duration
    And its Cause is "owner-decision", its text is the Engineer's last message, and it ended by "owner"

  Scenario: A green pull request that nobody merges is a Stop
    Given a Card in Review whose pull request has green CI
    When the pull request is not merged within the Time budget of MergePullRequest
    Then Conductor has one open Stop for that Card with the Cause "merge-not-run"

  Scenario: A closed Card whose Engineer session still runs is a Stop
    Given a Card that is closed
    When its Engineer's tmux session still runs on the next Poller pass
    Then Conductor has one open Stop for that Card with the Cause "session-not-ended"

  Scenario: A Stop changes nothing on the Card
    Given a Card with an open Stop
    When Conductor records, updates or ends the Stop
    Then Conductor runs no Command, moves no Card and writes no comment because of the Stop
