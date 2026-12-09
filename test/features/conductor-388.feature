Feature: The repo keeps Conductor's avatar

  Scenario: The avatar files exist and match the favicon
    Given the favicon priv/static/favicon.svg
    When a reader opens priv/static/images/avatar.svg and priv/static/images/avatar.png
    Then avatar.svg holds the same five wing paths and colors as the favicon, centered on a square of #222731
    And avatar.png is 1024 by 1024 pixels, rendered from avatar.svg
