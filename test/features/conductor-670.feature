Feature: Every CI job has a budget
  As the Owner
  So that a slow job or a stuck runner is fixed before it freezes the Cards
  I want Conductor to catalog each CI job and warn the TechLead when a job or the queue nears its budget

  Scenario: A new job name appears
    Given no budget names the job "PR QA / lint"
    When the CI Sensor reads its first 20 runs
    Then the catalog holds the job with a budget of 1.25 times the 90th percentile of its run time

  Scenario: The laws job grows
    Given the budget of the job "PR QA / laws" is 5 minutes
    When its 90th percentile over the last 24 hours reaches 4 minutes 30 seconds
    Then the TechLead's to-do list holds one item for the job, at 90% of its budget

  Scenario: The runner stops taking jobs
    Given a job waits in the queue and no job runs
    When the CI Sensor reads 10 minutes later
    Then the TechLead's list holds the item "a CI job waits 10 minutes and the runner runs nothing"
    And past 30 minutes the item is past its budget, and the Owner gets no email

  Scenario: The queue grows
    Given the budget of the 90th percentile of the queue wait is 5 minutes
    When the queue wait of the last hour reaches 4 minutes at the 90th percentile
    Then the TechLead's list holds one item for the queue
