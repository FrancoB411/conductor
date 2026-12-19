defmodule Conductor.Inputs.Sensors.MeasuresTest do
  # conductor#524: the Measures Sensor reads each prompt of the TechLead chat log from the AI Session Adapter, and
  # keeps only those that `Conductor.Core.EngineerState.from/2` names as the Owner's. conductor#581: it reads the merges
  # of the period from the GitHost and the statuses of master on each merge commit. The StateKeeper, the test GitHost
  # and the test Engineer give their answers through Mimic, in this process only.
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.MeasureInputs
  alias Conductor.Inputs.Sensors.Measures
  alias Conductor.Runtime.StateKeeper

  @from ~U[2026-12-17 05:00:00Z]
  @to ~U[2026-12-18 05:00:00Z]

  defp at(seconds), do: @from |> DateTime.add(seconds) |> DateTime.to_unix()

  test "the Measures Sensor keeps the Owner's lines: two typed lines, not the to-do list or the wake-up" do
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
    Mimic.stub(Fake, :merges, fn _from, _to -> {:ok, []} end)

    Mimic.stub(StateKeeper, :measures_due, fn ->
      {:ok, [%{period: "2026-12-17", from: @from, to: @to}]}
    end)

    test = self()

    Mimic.stub(StateKeeper, :update, fn fact ->
      send(test, {:fact, fact})
      :ok
    end)

    assert Measures.read() == :ok
    assert_received {:fact, %MeasureInputs{period: "2026-12-17", owner_messages: messages}}
    assert messages == [DateTime.add(@from, 3600), DateTime.add(@from, 10_800)]
  end

  test "the Measures Sensor reads each merge of the period and master's statuses on its merge commit" do
    merges = [
      %{card: "conductor#1", merged_at: DateTime.add(@from, 3600), merge_commit: "abc"},
      # A merge whose commit Gitea does not name has no statuses.
      %{card: "conductor#2", merged_at: DateTime.add(@from, 7200), merge_commit: nil}
    ]

    Mimic.stub(Fake, :merges, fn @from, @to -> {:ok, merges} end)

    Mimic.stub(Fake, :merge_statuses, fn "conductor#1", "abc" ->
      {:ok, %{ci: "failure", failed: ["smoke"]}}
    end)

    Mimic.stub(Conductor.FakeAISession, :prompts, fn _since -> {:error, :no_log} end)

    Mimic.stub(StateKeeper, :measures_due, fn ->
      {:ok, [%{period: "2026-12-17", from: @from, to: @to}]}
    end)

    test = self()

    Mimic.stub(StateKeeper, :update, fn fact ->
      send(test, {:fact, fact})
      :ok
    end)

    assert Measures.read() == :ok
    assert_received {:fact, %MeasureInputs{merges: read, owner_messages: :not_measured}}

    assert read == [
             %{card: "conductor#1", merged_at: DateTime.add(@from, 3600), ci: "failure"},
             %{card: "conductor#2", merged_at: DateTime.add(@from, 7200), ci: nil}
           ]
  end

  test "a failed read of the merges, or of master's statuses on a merge commit, sends no Fact" do
    Mimic.stub(Fake, :merges, fn _from, _to -> {:error, :down} end)

    Mimic.stub(StateKeeper, :measures_due, fn ->
      {:ok, [%{period: "2026-12-17", from: @from, to: @to}]}
    end)

    Mimic.stub(StateKeeper, :update, fn fact -> flunk("sent #{inspect(fact)}") end)

    assert capture_log(fn -> assert Measures.read() == :ok end) =~
             "could not read the merges of 2026-12-17: :down"

    merge = %{card: "conductor#1", merged_at: DateTime.add(@from, 60), merge_commit: "abc"}
    Mimic.stub(Fake, :merges, fn _from, _to -> {:ok, [merge]} end)

    Mimic.stub(Fake, :merge_statuses, fn _card, _commit ->
      {:error, :down}
    end)

    assert capture_log(fn -> assert Measures.read() == :ok end) =~
             ~s[could not read the merges of 2026-12-17: {"conductor#1", :down}]
  end
end
