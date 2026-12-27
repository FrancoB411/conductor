defmodule Conductor.Core.DataActsTest do
  # conductor#786: the places of a text in which data acts. The sample contains 40 sentences of the kind that the
  # TechLead writes: in the first 20 data acts, in the other 20 it does not.
  use ExUnit.Case, async: true

  alias Conductor.Core.DataActs

  doctest DataActs

  @data_acts [
    "The Card waits in Review.",
    "A green Card waits for one review after CI.",
    "The Card goes on by itself once each blocker closes.",
    "A closed Card leaves the Build queue.",
    "An unread Card keeps its open Stop.",
    "Each Card gets one Engineer, also after a restart.",
    "The file holds the end of the build log.",
    "An unchanged file keeps its address.",
    "The jobs table holds about 900 jobs.",
    "The saved row keeps the ids of the comments.",
    "The stale comment says that the runner runs 4 jobs.",
    "The to-do list holds each other Delay.",
    "The setting keeps its value.",
    "This guide says how we test.",
    "The start text gives the homework rule first.",
    "The last line says what changed.",
    "The label stays on the Card.",
    "The branch holds the newest master.",
    "For now, the commit waits, and the Engineer reads the log.",
    "The message says so (the note takes one line)."
  ]

  # The last sentence is a known wrong hit: the module acts, and "that reads the file" describes it.
  @data_does_not_act [
    "The Command update_branch changed the Card.",
    "The Card contains a Story.",
    "The Card is in Review.",
    "The file has 40 lines.",
    "The Engineer of the Card waits for an answer.",
    "The test for the setting runs in 2 seconds.",
    "The hook in the file starts the scan.",
    "The CI run of the branch stops at the first error.",
    "Conductor keeps the Card in Build.",
    "The Engineer waits for the TechLead.",
    "The StateKeeper holds one row for each Card.",
    "Conductor moves the Card into Review.",
    "The TechLead says that the Card is ready.",
    "The Card, says the Owner, is ready.",
    "The Owner read the comment. Conductor goes on.",
    "The profile holds.",
    "The Cards of this milestone are done.",
    "The worker runs the job and stops.",
    "The table has 900 rows after 1,000 Card runs.",
    "The module that reads the file gets a new name."
  ]

  test "at least 9 of 10 hits of the sample are right, and no right place is missed" do
    assert {20, 20} == {length(@data_acts), length(@data_does_not_act)}

    for sentence <- @data_acts, do: assert(DataActs.find(sentence) != [], sentence)

    wrong = Enum.filter(@data_does_not_act, &(DataActs.find(&1) != []))
    assert wrong == ["The module that reads the file gets a new name."]
    assert 20 / (20 + length(wrong)) >= 0.9
  end

  test "each place of a text is found, with its words and its line" do
    text = "The Card waits, and the file holds a list.\n\n```\nmix test\n```\n- a note says why"

    assert DataActs.find(text) ==
             [{"The Card waits", 1}, {"the file holds", 1}, {"a note says", 6}]
  end

  test "the module never counts code, quoted text and links" do
    for text <- [
          "Run this:\n```\nThe Card waits\n```",
          "I read `the Card waits` in the log.",
          ~s(The Owner wrote "the Card waits" today.),
          "The Owner wrote “the Card waits” today.",
          "Write 'the Card contains', never 'the Card holds'.",
          "[card 5: The Card waits in Review](https://git.dendral.net/x) is done.",
          "The file `a.ex` holds.",
          "An empty text:",
          ""
        ] do
      assert DataActs.find(text) == [], text
    end
  end

  test "an apostrophe is no quotation mark" do
    assert DataActs.find("The Owner's Card waits on the Engineers' answer.") ==
             [{"Owner's Card waits", 1}]
  end
end
