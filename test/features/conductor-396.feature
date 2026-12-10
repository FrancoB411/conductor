Feature: A story for each component that a page uses

  Scenario: Each used component has a story
    Given the function components that the templates of lib/conductor_web call
    When the story check runs
    Then each of them has a story under storybook/

  Scenario: A new component with no story
    Given a page that calls a function component with no story
    When the story check runs
    Then it fails and names that component

  Scenario: The repeated page blocks
    Given the big cards of the start page and the sections of the landing page
    When the reader opens the Storybook
    Then each block is a function component with its own story, and the pages call it
