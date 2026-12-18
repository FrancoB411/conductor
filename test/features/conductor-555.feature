Feature: CI cancels only the runs of an old commit, and Code Scan skips a text-only push
  As the Owner
  So that the workstation runs only the CI work that can still change a result
  I want a new push to stop the old runs, and a re-run never to stop a newer run

  Scenario: A new push cancels the old run
    Given PR QA runs on commit A of a pull request
    When the Engineer pushes commit B to the same pull request
    Then Gitea cancels the run of commit A and runs commit B

  Scenario: A re-run of an old commit leaves the newer run alone
    Given the run of commit B of a pull request is queued or in progress
    When somebody re-runs the run of the older commit A
    Then the run of commit B goes on and is not cancelled

  Scenario: Code Scan skips a text-only push
    Given a pull request that changes only Markdown, guides or docs
    When Code Scan runs
    Then it skips the cache, deps, Sobelow, the audits and the self-check, and reports success
