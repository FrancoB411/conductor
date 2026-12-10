Feature: The landing page has a preview card

  Scenario: A chat app reads the card
    Given the built site of mix site.build
    When a reader fetches index.html with no script
    Then its head names og:title, og:description, og:type website, og:url https://conductor.dendral.net/ and og:image with an absolute https URL
    And it names twitter:card summary_large_image and a meta description

  Scenario: The share image is served
    Given the built site
    When a reader fetches the og:image path
    Then it gets a PNG of 1200 by 630 pixels, under 300 KB

  Scenario: Only the public page advertises itself
    Given the start page on port 4010 and the Progress and Controls pages
    When a reader reads their head
    Then none names og:url or og:image
