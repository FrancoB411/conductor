Feature: A Card merges only when the shortcuts it fixes are gone
  As the Owner
  So that a closed upgrade Card means its shortcut is gone
  I want Conductor to hold the merge while a listed shortcut tag stays

  Scenario: A listed tag stays in the code
    Given a green Card in Build whose body says "Fixes shortcuts: [sc-0f9566ea] (conductor)"
    And the newest commit still holds that tag
    When the Walk runs BuildToReview
    Then NoShortcuts gives Fail, Conductor posts the tag and its file on the Card, and the Card does not merge

  Scenario: The listed tags are gone
    Given the same Card after the Engineer removed the tag
    When the Walk runs BuildToReview
    Then NoShortcuts gives Pass
