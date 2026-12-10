Feature: Conductor runs a Phoenix with no known advisory

  Scenario: Code Scan passes
    Given mix.lock pins phoenix 1.8.18
    When CI runs the job code-scan on the pull request
    Then mix hex.audit finds no package with a security advisory
    And the job passes
