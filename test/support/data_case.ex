defmodule Conductor.DataCase do
  @moduledoc """
  This module defines the setup for tests requiring
  access to the application's data layer.

  You may define functions here to be used as helpers in
  your tests.

  Finally, if the test case interacts with the database,
  we enable the SQL sandbox, so changes done to the database
  are reverted at the end of every test. If you are using
  PostgreSQL, you can even run database tests asynchronously
  by setting `use Conductor.DataCase, async: true`, although
  this option is not recommended for other databases.
  """

  use ExUnit.CaseTemplate

  alias Ecto.Adapters.SQL.Sandbox

  using do
    quote do
      alias Conductor.Runtime.Storage.Repo

      import Ecto
      import Ecto.Changeset
      import Ecto.Query
      import Conductor.DataCase
    end
  end

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    :ok
  end

  @doc """
  Sets up the sandbox based on the test tags. A test that is not async first takes SQLite's write lock
  (`take_write_lock/0`), then gets a fresh StateKeeper.
  """
  def setup_sandbox(tags) do
    pid =
      Sandbox.start_owner!(Conductor.Runtime.Storage.Repo,
        shared: not tags[:async]
      )

    on_exit(fn -> Sandbox.stop_owner(pid) end)

    unless tags[:async] do
      take_write_lock()
      forget_earlier_tests()
    end

    :ok
  end

  @doc """
  Takes SQLite's one write lock for the shared sandbox connection of a test that is not async, before the connection
  reads anything (conductor#456). The sandbox stops the owner of the earlier test, but the earlier connection rolls
  back a moment later, in its own process. Until then it holds the write lock. In WAL mode, SQLite does not wait for a
  connection that read first and then writes: it answers "Database busy" at once, whatever the `busy_timeout`. A
  write as the first statement does wait, up to the `busy_timeout` of `config/test.exs`. The sandbox never commits, so
  the connection then keeps the lock to the end of the test. The statement deletes no row.
  """
  @spec take_write_lock() :: :ok
  def take_write_lock do
    _result =
      Ecto.Adapters.SQL.query!(
        Conductor.Runtime.Storage.Repo,
        "DELETE FROM card_states WHERE 0",
        [],
        sandbox_subtransaction: false
      )

    :ok
  end

  @doc """
  Restarts the named StateKeeper on this test's sandbox (conductor#351), so it holds nothing of an earlier test. The
  StateKeeper outlives each test, and the sandbox rolls back only the rows of a test. Without the restart, a test that
  is not async would see the Facts, the Stops, the time and the Engineers that an earlier test left: each test org of
  the Gitea twin names its first Card `conductor#1`, so a Stop of an earlier test's `conductor#1` would end in the next
  test, and the Engineers of an earlier test would count against the Engineer limit (conductor#203). So each test sends
  its own Clock Fact. With no StateKeeper under the work supervisor, such as in a test that stopped the app, it does
  nothing.
  """
  @spec forget_earlier_tests() :: :ok
  def forget_earlier_tests do
    case Supervisor.terminate_child(Conductor.WorkSupervisor, Conductor.Runtime.StateKeeper) do
      :ok ->
        {:ok, _pid} =
          Supervisor.restart_child(Conductor.WorkSupervisor, Conductor.Runtime.StateKeeper)

        :ok

      {:error, :not_found} ->
        :ok
    end
  catch
    :exit, {:noproc, _call} -> :ok
  end

  @doc """
  A helper that transforms changeset errors into a map of messages.

      assert {:error, changeset} = Accounts.create_user(%{password: "short"})
      assert "password is too short" in errors_on(changeset).password
      assert %{password: ["password is too short"]} = errors_on(changeset)

  """
  def errors_on(changeset) do
    Ecto.Changeset.traverse_errors(changeset, fn {message, opts} ->
      Regex.replace(~r"%{(\w+)}", message, fn _, key ->
        opts |> Keyword.get(String.to_existing_atom(key), key) |> to_string()
      end)
    end)
  end
end
