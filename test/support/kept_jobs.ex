defmodule Conductor.Test.KeptJobs do
  @moduledoc """
  Reads the Commands that the jobs of one Card keep. A test reads the jobs of its own Card only: the StateKeeper
  outlives each test, so a Stop of an earlier test can keep a Delay job of another Card at a later test's Clock Fact.
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}],
    exports: []

  import Ecto.Query

  @doc "The name of each Command that a job of `card` keeps, in `state` or in any state (`:any`), sorted."
  @spec commands(String.t(), String.t() | :any) :: [String.t()]
  def commands(card, state \\ :any) do
    Oban.Job
    |> where([job], fragment("json_extract(?, '$.card')", job.args) == ^card)
    |> in_state(state)
    |> select([job], fragment("json_extract(?, '$.command')", job.args))
    |> then(&Oban.Repo.all(Oban.config(), &1))
    |> Enum.sort()
  end

  defp in_state(query, :any), do: query
  defp in_state(query, state), do: where(query, [job], job.state == ^state)
end
