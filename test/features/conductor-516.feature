Feature: Each stopped state is true and names someone who can end it
  As the Owner
  So that every stopped Card and every alert needs someone, and I trust what Conductor shows
  I want each stopped state to be true now and to name who ends it

  Scenario: A restart right after a merge
    Given Conductor merged a Card's pull request and then restarted before the GitHost Sensor read the merge
    When Conductor reads the Card
    Then the Card has no merge-not-run state, and the Owner gets no alert

  Scenario: The merge wait counts from what Conductor saw
    Given a Card whose CI turned green before Conductor started
    When the merge budget passes after Conductor's start
    Then the merge-not-run state starts then, not before

  Scenario: No CI started past its wait
    Given a Card in Build with no CI on its newest commit
    When the time "No CI started after" passes
    Then the item is on the TechLead's to-do list

  Scenario: A branch behind master lacks a new required job
    Given a Card whose branch is behind master, and master's CI files name a job that the branch does not run
    When Conductor walks the Card
    Then RequiredChecksReported passes, and MasterCurrent runs update_branch
