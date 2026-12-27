defmodule Conductor.Inputs.Sensors.GitHost.NewerMasterReader do
  @moduledoc """
  Reads the part of master that the branch of a Card lacks, for the GitHost Sensor (conductor#777). So the `PullRequest`
  Fact tells whether the Card needs a second CI run before its merge
  (`Conductor.Core.Facts.PullRequest.with_second_ci/2`). It reads only for a green, open pull request behind master, in a
  repo of `config :conductor, :merge_without_second_ci`. It reads through the GitHost Adapter and changes nothing.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.PullRequest

  @doc "The Fact `fact` with the answer whether its Card needs a second CI run. A failed read keeps the second CI run."
  @spec read(PullRequest.t()) :: PullRequest.t()
  def read(%PullRequest{merged: false, ci: "success", behind: master} = fact)
      when is_binary(master) do
    [repo, _number] = String.split(fact.card, "#", parts: 2)

    with true <- repo in Application.fetch_env!(:conductor, :merge_without_second_ci),
         {:ok, read} <- GitHost.newer_master(fact.card, fact.number, fact.head, master) do
      PullRequest.with_second_ci(fact, read)
    else
      _off_or_unread -> fact
    end
  end

  def read(fact), do: fact
end
