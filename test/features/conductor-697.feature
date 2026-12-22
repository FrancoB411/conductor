Feature: The Progress page is fast and its graphs are ready
  As the Owner
  So that I see the state of my work at once, each time I look
  I want all the data in under 2 seconds and the graphs of the open milestones ready before I open them

  Scenario: The page loads while Engineers work
    Given the data of 1,000 Card runs and running Engineers
    When the Owner opens the Progress page
    Then the page shows all its data within its work budget
    And the read of the lanes reads only the Stops of the Cards that it shows

  Scenario: The graphs load in the background
    Given a Progress page that shows its data
    When the Owner opens no drawer
    Then the page draws the graph of each open milestone in the background
    And the milestones of the Cards in play come first

  @e2e
  Scenario: The Owner opens a drawer after the graphs are ready
    Given a Progress page whose background drawing ended
    When the Owner opens the drawer of an open milestone
    Then the drawer opens with its graph and its animation
    And it shows no skeleton

  Scenario: A Shipped milestone stays quiet
    Given a Progress page with Shipped milestones
    When the page loads
    Then the page draws no graph of a Shipped milestone before the Owner opens its drawer
