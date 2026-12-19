Feature: A restart of Conductor keeps each wait's end
  As the Owner
  So that a stuck Card reaches the TechLead on time, also after a deploy
  I want Conductor to time each wait from a time that Gitea or Oban saved

  Scenario: Conductor restarts while a job has no status
    Given a Card in Build whose newest push is 9 minutes old, and a required job with no status and no job running
    When Conductor restarts, and 2 minutes pass
    Then the Card's ci-running Stop names the job with no status

  Scenario: Conductor restarts while an Engineer starts
    Given a Card in Build whose start job Oban inserted 4 minutes ago, and whose session sent no hook
    When Conductor restarts, and 2 minutes pass
    Then the Card has an engineer-not-started Stop

  Scenario: A new push starts the wait again
    Given a Card in Build whose "No CI started" Stop is open
    When the Engineer pushes a new commit
    Then the wait runs from the time of the new push
