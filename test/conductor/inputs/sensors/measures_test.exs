defmodule Conductor.Inputs.Sensors.MeasuresTest do
  # conductor#524: the Measures Sensor reads each prompt of the TechLead chat log from the AI Session Adapter, and
  # counts only those that `Conductor.Core.EngineerState.from/2` names as the Owner's. The StateKeeper and the test
  # Engineer give their answers through Mimic, in this process only.
  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Inputs.Sensors.Measures
  alias Conductor.Runtime.StateKeeper

  @from ~U[2026-12-17 05:00:00Z]
  @to ~U[2026-12-18 05:00:00Z]

  defp at(seconds), do: @from |> DateTime.add(seconds) |> DateTime.to_unix()

  test "the Measures Sensor counts the Owner's lines: two typed lines, not the to-do list or the wake-up" do
    wake_up =
      "test/fixtures/hooks/wake_up.json"
      |> File.read!()
      |> Jason.decode!()
      |> get_in(["input", "prompt"])

    to_do =
      Conductor.Prompts.fill("tech_lead/to_do",
        fingerprint: "v1:abc",
        time: "Thu 17 Dec 09:00",
        count: "1 item.",
        items: "1. conductor#446 waits on you."
      )

    prompts = [
      %{at: at(3600), text: "build 446"},
      %{at: at(7200), text: to_do},
      %{at: at(9000), text: wake_up},
      %{at: at(10_800), text: "Ship it."},
      # A line after the end of the day counts in the next day.
      %{at: DateTime.to_unix(@to), text: "Tomorrow."}
    ]

    Mimic.stub(Conductor.FakeAISession, :prompts, fn _since -> {:ok, prompts} end)

    Mimic.stub(StateKeeper, :measures_due, fn ->
      {:ok, [%{period: "2026-12-17", from: @from, to: @to, cards: []}]}
    end)

    test = self()

    Mimic.stub(StateKeeper, :update, fn fact ->
      send(test, {:fact, fact})
      :ok
    end)

    assert Measures.read() == :ok
    assert_received {:fact, %MeasureInputs{period: "2026-12-17", owner_messages: 2}}
  end
end
