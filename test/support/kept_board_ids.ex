defmodule Conductor.KeptBoardIds do
  @moduledoc """
  The kept ids of the Board (`Conductor.Adapters.GitHost.Gitea.BoardIds`) in a test (conductor#123). The tests share one
  store and one Board path, so the Gitea Adapter keeps no ids in the other tests. A test module with `async: false` calls
  `keep/0` in its setup: the Gitea Adapter then keeps the ids for the time of production, and the test starts and ends
  with none.
  """

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.BoardIds

  @doc "Keeps the ids as production does until the test ends, from an empty store, and counts the test's requests."
  @spec keep() :: :ok
  def keep do
    config = Application.fetch_env!(:conductor, Gitea)
    test = self()
    forget()
    Application.put_env(:conductor, Gitea, Keyword.delete(config, :board_ids_secs))

    :ok =
      :telemetry.attach(
        {__MODULE__, test},
        [:finch, :request, :start],
        &__MODULE__.count/4,
        test
      )

    ExUnit.Callbacks.on_exit(fn ->
      :telemetry.detach({__MODULE__, test})
      Application.put_env(:conductor, Gitea, config)
      forget()
    end)
  end

  @doc "The handler of each request that Finch sends: the test process gets its path."
  @spec count([atom()], map(), map(), pid()) :: :ok
  def count(_event, _measurements, %{request: request}, test) do
    send(test, {__MODULE__, request.path})
    :ok
  end

  @doc "Makes the kept ids `secs` seconds older."
  @spec age(pos_integer()) :: :ok
  def age(secs) do
    for {{BoardIds, _path, _title} = key, {board, read_at}} <- :persistent_term.get(),
        do: :persistent_term.put(key, {board, read_at - secs})

    :ok
  end

  @doc """
  The reads of the Board since the last call, in order: `:projects`, `:columns`, or `{:cards, id}` for the Cards of the
  column with the id `id`. It leaves out each other request.
  """
  @spec reads() :: [:projects | :columns | {:cards, String.t()}]
  def reads do
    receive do
      {__MODULE__, path} -> read(String.split(path, "/", trim: true)) ++ reads()
    after
      0 -> []
    end
  end

  defp read(["api", "v1", "orgs", _org, "projects"]), do: [:projects]
  defp read(["api", "v1", "orgs", _org, "projects", _id, "columns"]), do: [:columns]

  defp read(["api", "v1", "orgs", _org, "projects", _project, "columns", id, "issues"]),
    do: [{:cards, id}]

  defp read(_other), do: []

  defp forget do
    for {{BoardIds, _path, _title} = key, _kept} <- :persistent_term.get(),
        do: :persistent_term.erase(key)

    :ok
  end
end
