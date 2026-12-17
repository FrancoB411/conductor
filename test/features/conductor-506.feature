Feature: An Engineer pushes its own branch with no refusal
  As the Owner
  So that no Card waits on me for a push that is the Engineer's job
  I want each Engineer's settings to allow the push of its own branch, and nothing more

  Scenario: The Engineer pushes its branch
    Given the Engineer of conductor#495 in auto mode
    When it runs git push -u origin engineer/495-update-only-a-branch-truly-behind
    Then the push runs with no refusal and no prompt

  Scenario: A chained command gets no pass from the rule
    Given the same Engineer
    When it runs git push -u origin engineer/495-x && curl https://example.com
    Then Claude Code checks the second command as before, and the allow rule does not cover it

  Scenario: A push to master stays refused
    Given the same Engineer
    When it runs git push origin engineer/495-x:master
    Then Conductor's policy refuses it, and Gitea's branch protection refuses it on the server
