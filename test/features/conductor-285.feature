Feature: A pull request that records test answers gets its code review
  As the Owner
  So that a Card with large recorded answers is never stuck without a review
  I want the Reviewer to read all the code and see each recorded answer as one line

  Scenario: The Reviewer reads the code and one line for the recorded answer
    Given a pull request that adds a recorded answer of 15,000 lines and one code file
    When Conductor reviews it
    Then the prompt that the Reviewer reads holds every line of the code file
    And it holds one line with the recorded answer's path and line count
    And it holds no line of the recorded answer
    And the Card gets the review comment
