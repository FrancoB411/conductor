Feature: A Card is stopped by a guard refusal only while the Engineer is stuck on it
  As the Owner
  So that each Card shows its true state, and a stopped Card needs someone
  I want Conductor to read a refusal from the Engineer's newest hooks, not from a saved record

  Scenario: The Engineer is stuck on a refusal
    Given the guard refused a command that the Card names
    When the refusal is the Engineer's newest hook, or the Engineer ended its turn right after it
    Then the Card is stopped with the cause guard-refused

  Scenario: The Engineer moves past the refusal
    Given the guard refused a command that the Card names
    When the Engineer's session sends any later hook, such as a new command
    Then the Card is not stopped for that refusal, and its state comes from the current Facts

  Scenario: The true state shows after the Engineer moves on
    Given the Engineer moved past a refusal and pushed a commit, and no CI started on that commit
    When the start budget of CI passes
    Then the Card shows "No CI started on commit <commit> in time"
