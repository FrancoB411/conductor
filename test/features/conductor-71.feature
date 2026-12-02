Feature: A Check runs again when any Fact it reads changes
  As the Owner
  So that no Check result stands on inputs it did not see
  I want the fingerprint of each Check to hash every Fact the Check reads

  Scenario: The same Facts give the same fingerprint
    Given a CheckStep and its Facts
    When the Fingerprinter hashes them twice, once with CRLF line ends and trailing spaces
    Then both fingerprints are the same v1 hash

  Scenario: A changed Fact runs the Check again
    Given a CheckStep with a saved result
    When one Fact it reads changes and the newest commit stays the same
    Then the StateKeeper runs the CheckStep again

  Scenario: A Fact the Check does not read changes nothing
    Given a CheckStep with a saved result
    When a Fact that the CheckStep does not read changes
    Then the StateKeeper reuses the saved result

  Scenario: A CheckStep that names no Facts fails the build
    Given a CheckStep module that does not name the Facts it reads
    When the architecture test runs
    Then the build fails and names the module
