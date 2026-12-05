Feature: A merged Card shows its Deploy
  As the Owner
  So that I know a merged Card's change runs
  I want Conductor to read the Deploy of the Card's app

  Scenario: The Deploy after a merge succeeds
    Given a Card of a repo that Coolify deploys
    When its pull request merges and Coolify finishes the Deploy
    Then Conductor writes one comment on the Card that names the Deploy and its result

  Scenario: A failed Deploy is a Stop
    Given the same Card
    When the Deploy fails
    Then the Card gets a Stop with a Cause that names the Deploy
