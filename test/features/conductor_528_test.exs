defmodule Conductor.Features.Conductor528Test do
  # dendral/conductor#528: Conductor stops writing the unread Stop fields `engineer` and `last_hook`, and deletes the
  # one-time tasks `mix conductor.repair_links` and `mix conductor.prune_branches`. The columns stayed for the old copy
  # of a blue and green deploy until conductor#530 dropped them. So the old copy's scenario runs on a new SQLite file at
  # the schema of that deploy, the migration before conductor#530, and reads and writes the columns with raw SQL.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-528.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.StopsPass
  alias Conductor.Migrations
  alias Conductor.Runtime.Storage.Repo

  @moduletag :tmp_dir

  @t0 ~U[2026-12-01 05:13:00Z]

  # The newest migration during the deploy of conductor#528: the one before the drop of conductor#530.
  @deploy_schema 20_261_217_225_814

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: A new Stop

  defgiven ~r/^an idle Engineer on a Card in Build whose CI runs\z/, _, %{card: card} do
    drag_into_build(card)
    Fake.open_pull_request(card, "commit-1")
    Fake.set_ci(card, "pending")

    # The Engineer ends its turn, and the next read of the Card comes after it (conductor#600).
    HookPass.send(card, "Stop", @t0, %{"last_assistant_message" => "Done."})
    reconcile()
    :ok
  end

  defwhen ~r/^the StateKeeper starts a Stop for the Card\z/, _, _state do
    StopsPass.run(DateTime.add(@t0, 10))
    :ok
  end

  defthen ~r/^the new row of stops holds its Card, Cause, text and start\z/, _, %{card: card} do
    assert [[^card, "ci-running", "Done.", began_at]] =
             Repo.query!("SELECT card, cause, text, began_at FROM stops WHERE card = ?", [card]).rows

    assert began_at =~ "2026-12-01"
    :ok
  end

  defthen ~r/^its columns engineer and last_hook are empty\z/, _, _state do
    # conductor#530 drops both columns, so no row of stops holds a value in them.
    columns = Repo.query!("SELECT name FROM pragma_table_info('stops')").rows |> List.flatten()
    assert "card" in columns
    refute "engineer" in columns
    refute "last_hook" in columns
    :ok
  end

  # Scenario: The old copy during the deploy

  defgiven ~r/^the old copy runs on the database during a blue and green deploy\z/,
           _,
           %{tmp_dir: tmp} do
    # The old copy writes the columns that this copy no longer writes: they stay in the table until conductor#530.
    deploy = Migrations.start_repo(tmp)
    Migrations.run(deploy, Migrations.all(), :up, to: @deploy_schema)
    columns = for {name, _type, _not_null} <- Migrations.columns(deploy, "stops"), do: name
    assert "engineer" in columns
    assert "last_hook" in columns
    {:ok, %{deploy: deploy}}
  end

  defwhen ~r/^the old copy writes a Stop with engineer and last_hook\z/,
          _,
          %{card: card, deploy: deploy} do
    result =
      Ecto.Adapters.SQL.query(
        deploy,
        "INSERT INTO stops (card, engineer, cause, text, last_hook, began_at) VALUES (?, ?, ?, ?, ?, ?)",
        [card, "card-#{card}", "ci-running", "Done.", "Stop", @t0]
      )

    {:ok, %{result: result}}
  end

  defthen ~r/^the write succeeds, because both columns stay\z/,
          _,
          %{card: card, deploy: deploy, result: result} do
    assert {:ok, %{num_rows: 1}} = result

    assert Migrations.query!(
             deploy,
             "SELECT card, engineer, last_hook FROM stops WHERE card = '#{card}'"
           ) == [[card, "card-#{card}", "Stop"]]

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
end
