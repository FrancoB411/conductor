Feature: The Progress page shows each to-do item of no Card
  As the Owner
  So that the Progress page works exactly when something is wrong
  I want each to-do item of no Card shown with its text

  Scenario: The TechLead did not see a failed Deploy in time
    Given a Deploy of a commit failed at the build step
    And the TechLead read no to-do list within the time to see it
    When the Owner opens the Progress page
    Then the page loads
    And the Owner's to-do list shows "not seen by the TechLead" with the text of the failed Deploy
