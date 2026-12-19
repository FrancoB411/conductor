Feature: The Progress page stays live under any rate of Events
  As the Owner
  So that I can watch Conductor work at any load
  I want the Progress page to show its data fast and to stay live while Events arrive

  Scenario: The Owner opens the Progress page
    Given the StateKeeper takes 10 seconds for each read
    When the Owner opens the Progress page
    Then the page shows a skeleton of each panel, marked "Loading", within 1 second
    And each panel replaces its skeleton with its data when the load ends

  Scenario: The page draws a graph only when the Owner opens its drawer
    Given the roadmap holds 12 open milestones and 30 shipped milestones
    When the Owner opens the Progress page
    Then the page shows every panel within 2 seconds, with no graph drawn

  Scenario: Every page keeps its load work budget at full size
    Given the StateKeeper holds the data of 1,000 Card runs
    When CI mounts each page of Conductor
    Then the mount makes no StateKeeper read and draws no graph
    And the background load makes at most one read of each Query

  Scenario: A drawer shows a skeleton until its graph arrives
    Given the Owner sees the Progress page
    When the Owner opens the drawer of one milestone
    Then the drawer shows a skeleton, marked "Loading", at once
    And the drawer shows the graph when the server sends it

  Scenario: A burst of Events arrives during a load
    Given the Progress page loads its data
    When the EventBus sends 50 Events during that load
    Then the page starts one more load after the first load ends
    And the page starts no other load

  Scenario: The Owner presses a Lane card during a load
    Given the Progress page loads its data
    When the Owner presses a Lane card
    Then the page puts that Card on top at once

  Scenario: A load fails
    Given the StateKeeper does not answer a read
    When the Progress page loads its data
    Then the page keeps the data that it read last, and it shows the error notice

  Scenario: The Controls page gets a burst of Events
    Given the Controls page reads its data
    When the EventBus sends 50 Events during that read
    Then the page starts one more read after the first read ends
