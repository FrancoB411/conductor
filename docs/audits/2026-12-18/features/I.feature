# Group I of the audit of 2026-12-18: the CI workflows and the CI runner.
# Evidence: the TechLead's measures of the Gitea Actions runs on 2026-12-18, and conductor master bcfea85b.
# Card tags name the Cards on Sat 2026-12-19. A Scenario with no Card tag is a gap.

Feature: CI gives each commit one fast and true result
  As the Owner
  So that a Card waits on CI for as short a time as possible
  I want the CI runner to run each needed job once, on the newest commit, and to report a true result

  # CI 15:00, median 9 min a run, Card p90 64 min; measured
  @I1 @conductor-548 @conductor-555
  Scenario: A Card waits on CI less than 20 minutes
    Given the GitHost merged the pull requests of 10 Cards today
    When the Owner reads the Progress page
    Then "CI wait per Card (p90)" shows less than 20 minutes

  # CI 16:05, run 22349 cancelled 22374; .gitea/workflows
  @I2 @conductor-555
  Scenario: A re-run of an old commit keeps the run of the newest commit
    Given the CI runner runs CI on the newest commit of Card A
    When the TechLead runs CI again on an older commit of Card A
    Then the CI runner keeps the run of the newest commit

  # CI 16:05; .gitea/workflows
  @I3 @conductor-555
  Scenario: Code Scan skips a docs-only push
    Given the Engineer of Card A changes only Markdown files
    When the Engineer pushes the commit
    Then the CI runner skips the Code Scan job

  # CI 16:15, apt-get about 200 s a push; measured
  @I4 @conductor-589
  Scenario: A CI job installs no package
    Given the Engineer of Card A pushes a commit
    When the CI runner starts each job of the run
    Then no job runs apt-get

  # CI 15:10; lib/conductor/core/lifecycle/checks/code_review_passed.ex:53
  @I5 @conductor-590
  Scenario: A branch update from master keeps a passed code review
    Given Conductor recorded Pass for the code review of the head commit of Card A
    When Conductor updates the branch of Card A from master with no conflict
    Then Conductor runs no new ReviewCode for Card A

  # CI, 3:00 PM EST outage, run 22512; no path given
  # Workflow 2026-12-19: no code filed; the ci-running Stop already turns a stuck run into a Delay.
  @I6 @conductor-589
  Scenario: A run that can never start becomes a Delay
    Given the CI runner holds a job of Card A that waits on a job that never starts
    When the Clock passes the Time budget of the Cause ci-running
    Then Conductor sends the Owner one Delay message for Card A

  # Hand-off 5:35 PM EST; Dendral-Platform scripts/wait-ci.sh:5, :21
  # Workflow 2026-12-19: the false success did not come again; with no token, wait-ci.sh gives exit 1, the code of red CI.
  @I7 @Dendral-Platform-943
  Scenario: wait-ci.sh tells a missing token from red CI
    Given the Engineer of Card A runs a session with no GITEA_TOKEN
    When the Engineer runs scripts/wait-ci.sh conductor 580
    Then wait-ci.sh exits with code 4
    And wait-ci.sh prints that GITEA_TOKEN is not set
