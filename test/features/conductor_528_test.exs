defmodule Conductor.Features.Conductor528Test do
  # dendral/conductor#528: Conductor stops writing the unread Stop fields `engineer` and `last_hook`, and deletes the
  # one-time tasks `mix conductor.repair_links` and `mix conductor.prune_branches`. The columns stay for the old copy of
  # a blue and green deploy until conductor#530 drops them, so the test reads and writes them with raw SQL.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-528.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.Storage.Repo

  @t0 ~U[2026-12-01 05:13:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: A new Stop

  defgiven ~r/^an idle Engineer on a Card in Build whose CI runs\z/, _, %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")
    reconcile()
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Done."})
    :ok
  end

  defwhen ~r/^the StateKeeper starts a Stop for the Card\z/, _, _state do
    StopsPass.run(DateTime.add(@t0, 10))
    :ok
  end

  defthen ~r/^the new row of stops holds its Card, Cause, text and start\z/, _, %{card: card} do
    assert [[^card, "ci-running", "Done.", began_at, _engineer, _last_hook]] = rows(card)
    assert began_at =~ "2026-12-01"
    :ok
  end

  defthen ~r/^its columns engineer and last_hook are empty\z/, _, %{card: card} do
    assert [[_card, _cause, _text, _began_at, nil, nil]] = rows(card)
    :ok
  end

  # Scenario: The old copy during the deploy

  defgiven ~r/^the old copy runs on the database during a blue and green deploy\z/, _, _state do
    # The old copy writes the columns that this copy no longer writes: they must stay in the table.
    columns = Repo.query!("SELECT name FROM pragma_table_info('stops')").rows |> List.flatten()
    assert "engineer" in columns
    assert "last_hook" in columns
    :ok
  end

  defwhen ~r/^the old copy writes a Stop with engineer and last_hook\z/, _, %{card: card} do
    result =
      Repo.query(
        "INSERT INTO stops (card, engineer, cause, text, last_hook, began_at) VALUES (?, ?, ?, ?, ?, ?)",
        [card, "card-#{card}", "ci-running", "Done.", "Stop", @t0]
      )

    {:ok, %{result: result}}
  end

  defthen ~r/^the write succeeds, because both columns stay\z/, _, %{card: card, result: result} do
    assert {:ok, %{num_rows: 1}} = result
    assert [[_card, _cause, _text, _began_at, "card-" <> _, "Stop"]] = rows(card)
    :ok
  end

  # Scenario: The one-time tasks are gone

  defgiven ~r/^master after the merge\z/, _, _state do
    :ok
  end

  defwhen ~r/^a developer runs mix help\z/, _, _state do
    Mix.Task.load_all()
    {:ok, %{tasks: Mix.Task.all_modules() |> Enum.map(&Mix.Task.task_name/1)}}
  end

  defthen ~r/^the list holds no conductor.repair_links and no conductor.prune_branches\z/,
          _,
          %{tasks: tasks} do
    assert "conductor.status" in tasks
    refute "conductor.repair_links" in tasks
    refute "conductor.prune_branches" in tasks
    :ok
  end

  defp rows(card) do
    Repo.query!(
      "SELECT card, cause, text, began_at, engineer, last_hook FROM stops WHERE card = ?",
      [card]
    ).rows
  end
end
