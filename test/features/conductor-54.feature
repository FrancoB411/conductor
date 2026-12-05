Feature: Each Check of a Card shows on its pull request, and the old words stay out of Conductor
  As the Owner
  So that one word names one thing everywhere, and I see on the pull request which Check stops a Card
  I want Conductor to post each Check to the GitHost and the build to refuse the retired words

  Scenario: Conductor posts each Check that it ran as one commit status
    Given a Card in Build whose pull request is open and whose CI has not passed
    When the StateKeeper walks the Card
    Then the pull request's newest commit has the status "conductor/PullRequestOpen" with the state success
    And it has the status "conductor/CIGreen" with the state failure

  Scenario: Conductor's own statuses do not change CIGreen
    Given a pull request whose CI passed and that has the status "conductor/CIGreen" failure from an earlier walk
    When the StateKeeper walks the Card
    Then CIGreen gives Pass and Conductor posts "conductor/CIGreen" success

  Scenario: A result that did not change is not posted again
    Given a Card whose Checks Conductor posted for its newest commit
    When the StateKeeper walks the Card 10 more times with the same Facts
    Then Conductor posts no new status

  Scenario: A retired word fails the build
    Given a guide that holds the word "CheckStep"
    When the word check runs
    Then it fails and names the file, the line, the word and the word that replaces it

  Scenario: Master holds no retired word
    Given the conductor repo after this Card
    When the word check runs on lib, guides, docs, priv, test, config and ROADMAP.md
    Then it passes
