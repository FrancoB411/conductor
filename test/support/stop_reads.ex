defmodule Conductor.Runtime.Storage.StopReads do
  @moduledoc """
  Tells which Stops a read of the StateKeeper reads (conductor#697): `during/1` listens to the Ecto queries of the Repo
  while a function runs, and gives the Card of each row that SQLite returned from the `stops` table. It lives in the
  boundary of Runtime, as `Conductor.Runtime.Storage.FullRuns` does.
  """

  @event [:conductor, :runtime, :storage, :repo, :query]

  @doc "The result of `read`, and the Card of each row of the `stops` table that it read."
  @spec during((-> result)) :: {result, [String.t()]} when result: term()
  def during(read) do
    test = self()
    id = {__MODULE__, make_ref()}
    # Ecto selects the fields of a Stop in the order of its schema: the id, then the Card.
    :ok =
      :telemetry.attach(
        id,
        @event,
        fn _event, _measurements, meta, _config ->
          with %{source: "stops", result: {:ok, %{rows: rows}}} when is_list(rows) <- meta,
               do: send(test, {:stops_read, Enum.map(rows, &Enum.at(&1, 1))})
        end,
        nil
      )

    try do
      result = read.()
      {result, drain([])}
    after
      :telemetry.detach(id)
    end
  end

  defp drain(cards) do
    receive do
      {:stops_read, more} -> drain(cards ++ more)
    after
      0 -> cards
    end
  end
end
