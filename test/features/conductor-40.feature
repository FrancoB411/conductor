Feature: Conductor deploys each new master commit on its own
  As the Owner
  So that each merge of Conductor goes live and one copy only does the work
  I want Conductor to start the new version on the free copy, smoke test it, and hand the lock over to it

  Scenario: A merge goes live with no hand step
    Given Blue holds the lock and runs commit A of master
    When commit B reaches master
    Then Green runs commit B and holds the lock, and Blue has stopped

  Scenario: One copy only runs the reconcile during a Deploy
    Given Blue holds the lock and Green is the standby for commit B
    When Green starts and runs its smoke test
    Then Green runs no reconcile and no Command until Blue lets go of the lock

  Scenario Outline: A failed Deploy keeps the old copy working
    Given Blue holds the lock and runs commit A of master
    When commit B reaches master and its <step> fails
    Then Blue keeps the lock at commit A, Green has stopped, and commit B is recorded as failed
    And Conductor does not deploy commit B again

    Examples:
      | step       |
      | build      |
      | smoke test |

  Scenario: The new copy knows every Card at once
    Given a Card in Review, and Blue holds the lock
    When Green takes the lock after a Deploy
    Then the StateKeeper of Green gives the Card's Stage before its first reconcile, and no Command is picked again

  Scenario: The start command starts no second copy
    Given Blue holds the lock
    When the Owner runs make start
    Then the start command says that Blue works at commit A, and starts no copy
