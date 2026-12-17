Feature: Each Rule in a Guide names the Check that keeps it
  As the Owner
  So that I can see in a Guide which Rules have a Check
  I want each Rule that a Card adds to name its Check on the same line

  Scenario: A Rule in a Guide that names its Check passes the review
    Given a Card whose Enforced Rules line names a Rule and its check file
    And a pull request that adds the check file and the Rule to a Guide with "kept by" and that file
    When Conductor reviews it
    Then the ENFORCED row of that line passes

  Scenario: A Rule in a Guide without its Check gets the exact fix
    Given a Card whose Enforced Rules line names a Rule and its check file
    And a pull request that adds the check file and the Rule to a Guide with no "kept by"
    When Conductor reviews it
    Then the ENFORCED row of that line fails
    And it names the Guide, the line and the text "kept by" with the check file
