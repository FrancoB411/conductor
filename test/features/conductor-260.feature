Feature: The Engineer builds each check that its Card names
  As the Owner
  So that each rule has its check, and no Card waits on a gate
  I want the Engineer to get the checks as tasks and the exact fix when one is missing

  Scenario: The Engineer gets the checks at the start
    Given a Card whose Enforced Rules section names a test file
    When Conductor starts the Engineer
    Then the first prompt lists that test file as a task

  Scenario: A named check is missing from the pull request
    Given a Card that names a test file in Enforced Rules
    And a pull request with no such file
    When Conductor reviews the pull request
    Then the review row fails, quotes the Card's line and names the file
    And the Engineer gets a Fresh Start with the review comment

  Scenario: A guide names a check file that does not exist
    Given a pull request that changes a guide line to name a check file that does not exist
    When CI runs
    Then the test fails and names the guide, the line, the file and the two ways out

  Scenario: Checked by review is a valid answer
    Given a Card line "checked by review:" with a reason
    When Conductor reviews the pull request
    Then the row passes
