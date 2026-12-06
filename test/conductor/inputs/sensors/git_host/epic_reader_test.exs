defmodule Conductor.Inputs.Sensors.GitHost.EpicReaderTest do
  @moduledoc """
  The GitHost Sensor reads the `Epic` Fact of a Card: its Epic, the Epic's Feature, and the Epic test on the newest
  commit (dendral/conductor#201; lib/conductor/inputs/sensors/git_host/epic_reader.ex).
  """

  # Not async: the test GitHost is a named process.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.Epic
  alias Conductor.Inputs.Sensors.GitHost.EpicReader

  setup do
    start_supervised!(Fake)
    :ok
  end

  test "a Card of no Epic gives a Fact of no Epic, with no read" do
    assert EpicReader.read("conductor#7", "### Now We Can\nAll.", "c0ffee1") ==
             %Epic{card: "conductor#7"}
  end

  test "an Epic that the GitHost cannot read gives one problem, so SpecValid fails the Card" do
    assert %Epic{epic: "conductor#300", problems: ["the Epic conductor#300 cannot be read"]} =
             EpicReader.read("conductor#7", "Epic: conductor#300\n", nil)
  end

  test "an open Epic with a Feature, before the pull request has a commit, gives no Epic test" do
    Fake.add_card("conductor#300")
    feature = "Feature: F\n  Scenario: S\n    Given a\n    When b\n    Then c\n"
    Fake.write_card("conductor#300", "### Epic\n```gherkin\n" <> feature <> "```\n")

    assert %Epic{open?: true, problems: [], scenarios: [%{name: "Scenario: S"}], test: nil} =
             EpicReader.read("conductor#7", "Epic: conductor#300\n", nil)
  end
end
