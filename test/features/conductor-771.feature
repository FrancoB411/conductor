Feature: The two browser jobs take about the same time
  As the Owner
  So that each Card waits less for CI
  I want CI to split the browser tests by the time of every test file

  Scenario: CI splits the files
    Given the measured time of each browser test file
    When CI splits the files into two parts
    Then the two parts differ by less than 1 minute

  Scenario: A Card adds a browser test file
    Given a new browser test file with no measured time
    When the test suite runs
    Then one test fails and names the file and the command that measures it

  Scenario: The jobs keep their budget
    Given the merged change
    When Conductor reads the CI jobs of a day
    Then the 90th percentile of "PR QA / e2e-1" and of "PR QA / e2e-2" is under 8 minutes
