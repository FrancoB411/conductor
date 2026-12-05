Feature: Each guide states its Owner rule and its current rule, and links the decision log once
  As the Owner
  So that an agent knows the why of a guide and reads one current rule, not a chain of records
  I want each guide to quote the Owner's rule it serves, state its current rule itself, and link the decision log once

  Scenario: A guide opens with the Owner's rule
    Given a guide in guides/
    When an agent reads its "Purpose and Goals"
    Then its first line quotes the one Owner rule that the guide serves, in the Owner's words, with its source

  Scenario: A guide links the decision log once
    Given a guide in guides/
    When the guide test runs
    Then the guide has exactly one link to the decision log and no link to a single record

  Scenario: The log shows the current record
    Given a topic with more than one record
    When an agent reads the decision log
    Then the log names the one record that holds the current rule for that topic
