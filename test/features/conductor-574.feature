Feature: A fix Command runs once for each input, and every input is in its key
  As the Owner
  So that no Card sits green and behind master because an old key drops its update
  I want each fix's fingerprint computed from every input that the fix Command gets

  Scenario: An update that changed nothing, then master moves
    Given a Card in Build with green CI on head H, whose branch has master M1
    And Gitea reported mergeable false for a moment, so Conductor ran update_branch on H, which changed nothing
    When master moves to M2, and the merge queue gives the Card its turn
    Then Conductor runs update_branch on H for master M2

  Scenario: A real conflict after an update that changed nothing
    Given Conductor ran update_branch on H for master M1, which changed nothing
    When master moves to M2, and Gitea reports a conflict
    Then Conductor runs update_branch on H for master M2, and the Engineer gets the conflict

  Scenario: The same input runs once
    Given Conductor ran update_branch on H for master M2
    When the merge queue gives the Card its turn again, with H and M2
    Then ObanUniqueJob drops the repeat

  Scenario: A request to run the Check again still runs the fix once more
    Given Conductor ran update_branch on H for master M2
    When the TechLead runs MasterCurrent again
    Then Conductor runs update_branch on H once more
