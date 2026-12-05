Feature: A Command tries to pass its failed check, and stops a Card only for a person's decision
  As the Owner
  So that a Card stops only when a person must decide, and I read one clear question when it stops
  I want each failed check fixed the best way: by the party that the design gives that fix to

  Scenario: A failed check with a known fix applies the fix and the Command goes on
    Given a Card whose pull request is behind master
    And the GitHost refuses the merge because the branch is behind master
    When ObanUniqueJob runs the Command MergePullRequest
    Then the Command updates the branch from master
    And the Command gives no error, so the Card goes on to the next walk

  Scenario: A Command that needs the Card on the Board puts it in Draft for the Owner's approval
    Given a Card that is in no column of the Board project
    When a Command that needs the Card on the Board runs for that Card
    Then Conductor puts the Card in Draft with the GitHost Adapter's add (conductor#77)
    And Conductor writes one comment: the Card was on no column, it is in Draft now, and the Owner's move into Build approves it
    And Conductor puts no other Card in Draft: it never sweeps for Cards with no column

  Scenario: A merge conflict goes to the Engineer
    Given a Card whose branch the GitHost cannot update from master
    When the Command MergePullRequest gets the GitHost's refusal
    Then Conductor types the GitHost's reason into the Engineer's session, to merge master and push
    And the Card stays in Review, and the merge runs again after the push
    And Conductor types no second line for the same newest commit

  Scenario: Conductor updates a branch behind master in Build
    Given a Card in Build whose pull request is behind master and has no conflict
    When the Walk runs BuildToReview
    Then MasterCurrent fails, Conductor updates the branch once for that master commit, and CI runs on the new commit

  Scenario: A conflict in Build goes to the Engineer
    Given a Card in Build whose branch the GitHost cannot update from master
    When the update is refused
    Then the Engineer gets one line that names the conflict, and the Card stays in Build
