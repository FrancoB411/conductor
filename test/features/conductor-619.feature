Feature: The Progress tray charts the last 24 hours
  As the Owner
  So that I read each measure at any hour, and a quiet night or a new day never empties a chart
  I want each chart and each headline value over the last 24 hours

  Scenario: A chart stays full after midnight
    Given Gitea merged 6 Cards between 2 PM and 10 PM yesterday, and 1 Card at 12:40 AM
    When the Owner opens the Progress page at 1:15 AM
    Then each of the eight charts shows the hours from 2 AM yesterday to now
    And the chart of "Build to merge" holds a value for each hour from 2 PM yesterday

  Scenario: A rate measure counts the merges of the last 24 hours
    Given Gitea merged 5 Cards in the last 24 hours, and their CI rounds took 5, 8, 10, 12 and 44 min
    When the Owner opens the Progress page
    Then "Minutes per CI round" shows the p90 of those 5 rounds

  Scenario: A merge older than 24 hours leaves the tray
    Given Gitea merged one Card 25 hours ago and no Card since
    When the Owner opens the Progress page
    Then "Cards merged per hour" counts no merge, and "Build to merge" shows "not measured"

  Scenario: The merged-today count still starts at midnight
    Given Gitea merged 6 Cards yesterday evening, and 1 Card at 12:40 AM
    When the Owner opens the Progress page at 1:15 AM
    Then the page head shows "Merged today 1"

  Scenario: A quiet night is no hour off goal
    Given Gitea merged no Card between 11 PM and 9 AM
    When the Owner opens the Progress page at 9:30 AM
    Then the line of "Cards merged per hour" is green for each hour before 9 AM

  Scenario: The axis names the clock hours of the window
    Given the Owner opens the Progress page at 3:15 AM
    When the tray draws the charts
    Then the axis shows 6 AM, 12 PM and 6 PM at their hours, 12 AM at midnight, and "now" at the right
