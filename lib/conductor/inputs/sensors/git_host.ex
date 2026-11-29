defmodule Conductor.Inputs.Sensors.GitHost do
  @moduledoc """
  Reads the pull request of a Card and its CI result (guides/architecture/modules.md, section 1), and sends them to the
  StateKeeper as a `PullRequest` Fact. It reads through the GitHost Adapter and changes nothing.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Runtime.StateKeeper

  @doc "Reads the pull request of `card` and sends it to the StateKeeper."
  # shortcut: the test calls read/1, the Timers cards run each Sensor at an interval
  @spec read(String.t()) :: :ok
  def read(card) do
    {:ok, pull_request} = GitHost.pull_request(card)
    StateKeeper.update(fact(card, pull_request))
  end

  defp fact(card, nil), do: %PullRequest{card: card}

  defp fact(card, pull_request),
    do: %PullRequest{
      card: card,
      number: pull_request.number,
      head: pull_request.head,
      ci: pull_request.ci,
      merged: pull_request.merged
    }
end
