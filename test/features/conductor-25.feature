Feature: The build fails on a copied short function
  As the Owner
  So that each pull request I review has one copy of each piece of logic
  I want the copied code check to catch a short function, not only a large block

  Scenario: A copied 3-line pipe fails the build
    Given a pull request that copies a 3-line pipe function from one module into another
    When the Engineer runs mix precommit
    Then the build fails and names both places

  Scenario: Master passes the lower limit
    Given master with this pull request
    When the Engineer runs mix credo --strict
    Then it reports 0 issues
