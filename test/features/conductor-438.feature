Feature: The browser tests run in two parallel parts

  Scenario: Each e2e test runs in exactly one part
    Given the e2e tests of master
    When CI runs PR QA on a pull request that changes code
    Then two e2e jobs run at the same time
    And each e2e test runs in exactly one of them

  Scenario: A failed e2e test fails the gate
    Given an e2e test that fails
    When CI runs PR QA
    Then the e2e job that runs it fails
    And the job test fails and names that e2e job
