Feature: Conductor rebuilds its state from Gitea and the job queue
  As the Owner
  So that a restart gives the same state, from one source of each fact
  I want Conductor to read each Card from Gitea and each done Command from the job queue

  Scenario: A restart while a merge is done but not read
    Given a Card in Review whose merge_pull_request job completed, and the GitHost Sensor has not read the merge
    When Conductor starts empty
    Then the Card gets no merge-not-run or owner-decision Stop

  Scenario: A restart while a Card waits on Conductor's next Command
    Given a Card that no Rule names, whose newest acting job completed 8 minutes ago, with an acting budget of 10 minutes
    When Conductor starts empty and 3 minutes pass
    Then the Card has a conductor-error Stop from the end of the acting budget

  Scenario: A restart repeats no Command
    Given a Card in Build that did not change while Conductor was down
    When Conductor starts empty and the Board Sensor reads the Card
    Then the job queue runs no Command again for the Card

  Scenario: A restart while a requested review waits
    Given the TechLead asked to run CodeReviewPassed of a Card again, and its review job waits in Oban
    When Conductor restarts and reads the Card
    Then the Card stays in Build with the stop of CodeReviewPassed, and no Fresh Start runs

  Scenario: The answer of the request comes after the restart
    Given the restart of the scenario above
    When the review job posts a failed review that names the time of the request
    Then the Engineer gets one Fresh Start keyed with the time of the request

  Scenario: An old copy leaves a review job running
    Given a review_code job that the old copy left in the state executing at a hand-over
    When 12 minutes pass after the job started
    Then Oban puts the job back, and the new copy runs it

  Scenario: A restarted Engineer ends the ask to end its session
    Given Conductor asked to end a Card's session, and then a restart_engineer job completed with "done"
    When Conductor starts empty and gives the Stops
    Then the Card gets no session-not-ended Stop
