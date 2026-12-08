defmodule Conductor.Runtime.SettingsTest do
  @moduledoc """
  The integration test of a saved Setting (conductor#203; guides/architecture/ui-and-operations.md, section 3): the
  StateKeeper saves each Setting in the `settings` table, each reader reads the saved value at its next pass with no
  restart, and the value stays after a restart of the StateKeeper.
  """

  # Not async: the StateKeeper is one named process, and the test restarts it.
  use Conductor.DataCase, async: false

  alias Conductor.Core.Facts.Engineers
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.Setting

  setup do
    Phoenix.PubSub.subscribe(Conductor.PubSub, "events")
    :ok
  end

  test "a saved Setting holds at the next pass, with no restart" do
    assert {:ok, %{settings: %{"max_running_cards" => 6}, saved?: false}} = StateKeeper.controls()

    assert {:ok, %{"max_running_cards" => 1}} =
             StateKeeper.save_settings(%{"max_running_cards" => 1})

    :ok = StateKeeper.update(%Engineers{engineers: []})

    assert_received {:event, %{waiting: _waiting, running: 0, limit: 1}}
    assert {:ok, %{settings: %{"max_running_cards" => 1}, saved?: true}} = StateKeeper.controls()
  end

  test "a saved Setting stays after a restart of the StateKeeper" do
    {:ok, _settings} =
      StateKeeper.save_settings(%{"max_running_cards" => 2, "rate_up_below" => 5})

    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    assert {:ok, %{settings: settings}} = StateKeeper.controls()
    assert %{"max_running_cards" => 2, "rate_up_below" => 5, "max_engineers" => 6} = settings
  end

  test "a value that a Setting may not take saves nothing, and names each reason" do
    assert {:error, {:invalid, reasons}} =
             StateKeeper.save_settings(%{"max_running_cards" => 9, "colour" => 1})

    assert Map.keys(reasons) == ["colour", "max_running_cards"]
    assert Repo.all(Setting) == []
  end
end
