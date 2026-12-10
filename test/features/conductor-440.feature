Feature: The preview card shows the wing avatar

  Scenario: A chat app reads the avatar
    Given the built site of mix site.build
    When a reader fetches index.html with no script
    Then its og:image is https://conductor.dendral.net/images/avatar.png
    And og:image:width and og:image:height are 1024
    And twitter:card is summary

  Scenario: The avatar is served
    Given the built site
    When a reader fetches the og:image path
    Then it gets a PNG of 1024 by 1024 pixels, under 300 KB
