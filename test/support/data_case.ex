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
  Sets up the sandbox based on the test tags.
  """
  def setup_sandbox(tags) do
    pid =
      Sandbox.start_owner!(Conductor.Runtime.Storage.Repo,
        shared: not tags[:async]
      )

    on_exit(fn -> Sandbox.stop_owner(pid) end)
    unless tags[:async], do: forget_engineers()
    :ok
  end

  # The StateKeeper outlives each test, and the sandbox rolls back the starts of the Engineers that a test kept. So a
  # test that is not async starts with an empty Build queue (conductor#203): the Engineers that the newest `Engineers`
  # Fact of an earlier test named would count against the Engineer limit, and the Cards that an earlier test put in
  # Build would take the free places first. A StateKeeper that a test restarts at that moment starts with neither.
  defp forget_engineers do
    _state =
      :sys.replace_state(Conductor.Runtime.StateKeeper, fn state ->
        %{put_in(state.turns.seen.running, []) | build_order: []}
      end)

    :ok
  catch
    :exit, _reason -> :ok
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
