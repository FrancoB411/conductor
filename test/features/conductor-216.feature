Feature: Conductor reads the input label by its scoped name
  As the Owner
  So that the Irreversible label means one thing to every Check
  I want the org label and the repo label to have one scoped name, change/irreversible

  # Narrowed by the Owner, Sat 2026-12-05, 1:08 AM EST (comment 216-scope-1): only the input label gets a scope.
  # The Now and Delay labels stay as they are, until card 182 replaces them.
  Scenario: The repo and org labels read as one
    Given a Card with the org label irreversible and no repo label
    When the Reversible CheckStep runs
    Then it gives Fail, as for the repo label Irreversible
