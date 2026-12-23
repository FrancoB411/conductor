Feature: The work budget of a page is the same in each run
  As an Engineer
  So that a red test always tells me about my change
  I want the test to count only the work of one page load

  Scenario: The same page gives the same count
    Given the data of 1,000 Card runs
    When the test counts the load of the Progress page 50 times
    Then the highest count is at most 10% over the lowest

  Scenario: A page that does twice the work still fails
    Given a page that reads its data twice
    When the work budget test runs
    Then the test fails and names the page and its count
