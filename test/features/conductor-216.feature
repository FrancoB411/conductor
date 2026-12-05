Feature: Conductor reads the input label by its scoped name
  As the Owner
  So that the Irreversible label means one thing to every Check
  I want the org label and the repo label to have one scoped name, change/irreversible

  Scenario: The repo and org labels read as one
    Given a Card with the org label irreversible and no repo label
    When the Reversible CheckStep runs
    Then it gives Fail, as for the repo label Irreversible
