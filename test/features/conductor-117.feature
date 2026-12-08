Feature: Each Engineer session reports its exit and its token counts
  As the Owner
  So that Conductor always knows when an Engineer's session stopped, and what it cost
  I want the wrapper of each Engineer session to send its exit and its token counts to the API

  Scenario: A session that ends reports its exit and its tokens
    Given an Engineer session that the ClaudeCode Adapter started in its wrapper
    When the AI Coding Tool ends with exit code 0
    Then Conductor records the end of the session, exit code 0 and its token counts, for the Card

  Scenario: A session that crashes still reports
    Given an Engineer session that the ClaudeCode Adapter started in its wrapper
    When the AI Coding Tool stops with a signal
    Then Conductor records the end of the session with the code of the signal and the token counts it used

  Scenario: A wrapper that the API does not answer gives up in time
    Given the API does not answer in 2 seconds
    When the AI Coding Tool of an Engineer ends
    Then the wrapper ends in 10 seconds or less, and writes the unsent report to the log of the session

  Scenario: A session reports only for its own Card
    Given the Engineer token of Card A
    When a wrapper sends the end of a session for Card B with it
    Then the Authenticator refuses it, and Conductor records nothing for Card B
