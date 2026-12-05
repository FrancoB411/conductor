Feature: The release screens share one approved design
  As the Owner
  So that the landing page, the Progress page, the public board and the Controls page look like one product
  I want the whole screens designed and approved first, then the parts they share made into components

  # The Owner approves in the side doc; until then the scenarios after the approval stay pending (conductor#248).
  @pending
  Scenario: The Owner approves the whole screens first
    Given the screen mockups, started from the Dendral Dashboard's design and daisyUI's ready-made components
    When the Owner opens the design side doc
    Then it shows the landing page, the Progress page, the public board and the Controls page as whole pages at 1440 px and 390 px
    And each page shows its data states: no data, one item, short, long, and error where it applies
    And the doc records the Owner's approval of each screen

  @pending
  Scenario: Each part that repeats across the approved screens is a component with its states
    Given the Owner approved the four screens
    When the Owner opens the Phoenix Storybook of Conductor
    Then each part that repeats across the screens has one story page that holds all its states, at 1440 px and 390 px
    And each story state looks as the part looks on the approved screens

  Scenario: The screens use one theme
    Given the approved design
    When a test reads the stylesheets of the four screens
    Then each color, spacing, radius and type size comes from the one daisyUI theme of assets/css/app.css

  Scenario: No component rule repeats a literal value
    Given the stylesheets and templates of Conductor
    When the check runs
    Then it finds no literal color or spacing value outside the theme file

  @pending
  Scenario: Each screen Card tests its page against its approved design
    Given conductor#46, conductor#182 and conductor#203 wait on this Card
    When this Card closes
    Then each of them names its approved screen, its story states and a visual test that snapshots both at 1440 px and 390 px
