Feature: A Delay reason in words

  Scenario: The Delay comment starts with its marker
    Given Conductor's Delay comment on Dendral-Platform#758 is "<!-- from=conductor -->\nNo CI started on commit 2312249 in time. ..."
    When the Action log writes the Reason of report_delay
    Then the Reason is "Alerted the Owner of a Delay: No CI started on commit 2312249 in time."
