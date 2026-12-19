defmodule Conductor.Inputs.Sensors.GitHost.EpicReaderTest do
  @moduledoc """
  The GitHost Sensor reads the `Epic` Fact of a Card: the milestone that holds it, the Feature in the milestone's
  description, and the Epic test on the newest commit (dendral/conductor#201, dendral/conductor#425;
  lib/conductor/inputs/sensors/git_host/epic_reader.ex).
  """

  # Not async: the test GitHost is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.Epic
  alias Conductor.Core.Lifecycle.Checks.SpecValid
  alias Conductor.Inputs.Sensors.GitHost.EpicReader
  alias Conductor.Test.CardText

  @feature "Feature: F\n  Scenario: S\n    Given a\n    When b\n    Then c\n"

  setup do
    start_supervised!(Fake)
    Fake.add_card("conductor#7")
    :ok
  end

  test "a Card in no milestone gives a Fact of no Epic, with no read" do
    Fake.fail_milestones(:unreachable)
    assert EpicReader.read("conductor#7", nil, "c0ffee1") == %Epic{card: "conductor#7"}
  end

  test "a milestone that the Sensor cannot read gives one problem, so SpecValid fails the Card" do
    Fake.add_milestone("conductor", 7, "```gherkin\n" <> @feature <> "```\n", ["conductor#7"])
    Fake.fail_milestones(:unreachable)

    assert %Epic{epic: "conductor#m7", problems: [problem]} =
             epic = EpicReader.read("conductor#7", 7, nil)

    assert problem == "the milestone conductor#m7 cannot be read"

    facts =
      %{} |> Facts.put(%Card{card: "conductor#7", body: CardText.valid()}) |> Facts.put(epic)

    assert SpecValid.check(facts) == :fail
  end

  test "a plain milestone, with no gherkin block, gives a Fact of no Epic" do
    Fake.add_milestone("conductor", 1, "The Cards of the Known breaks list.", ["conductor#7"])
    assert EpicReader.read("conductor#7", 1, "c0ffee1") == %Epic{card: "conductor#7"}
  end

  test "an open milestone with a Feature, before the pull request has a commit, gives no Epic test" do
    Fake.add_milestone("conductor", 7, "Dates.\n```gherkin\n" <> @feature <> "```\n", [
      "conductor#7"
    ])

    assert %Epic{
             epic: "conductor#m7",
             open?: true,
             problems: [],
             scenarios: [%{name: "Scenario: S"}],
             test: nil
           } = EpicReader.read("conductor#7", 7, nil)
  end

  # conductor#526: the first prompt of an Engineer holds the Feature as the milestone writes it.
  test "a well-formed milestone gives a Fact whose feature holds the text of the Feature" do
    Fake.add_milestone("conductor", 7, "Dates.\n```gherkin\n" <> @feature <> "```\nNotes.\n", [
      "conductor#7"
    ])

    assert %Epic{feature: @feature, problems: []} = EpicReader.read("conductor#7", 7, nil)
  end

  test "the Epic test comes from the files named after the milestone, on the newest commit" do
    Fake.add_milestone("conductor", 7, "```gherkin\n" <> @feature <> "```\n", ["conductor#7"])
    Fake.put_file("conductor", "test/features/epic-conductor-m7.feature", @feature)
    Fake.put_file("conductor", "test/features/epic_conductor_m7_test.exs", "@tag :gap\n")

    assert %Epic{test: %{commit: "c0ffee1", scenarios: [%{name: "Scenario: S"}], gap?: true}} =
             EpicReader.read("conductor#7", 7, "c0ffee1")
  end
end
