defmodule Conductor.Inputs.Sensors.GitHost.PullRequestReader do
  @moduledoc """
  Reads the pull request of a Card and the Comments on the Card and its pull request for the GitHost Sensor
  (guides/architecture/modules.md, section 1). The pull request, its CI result and the files it changes give the
  Card's `PullRequest` Fact; every comment on the Card and on that pull request gives its `Comments` Fact, which keeps
  those of the Owner and the TechLead (conductor#57). It reads through the GitHost Adapter and changes nothing.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.Comments
  alias Conductor.Core.Facts.PullRequest

  @doc "The `PullRequest` Fact and the `Comments` Fact of `card`."
  @spec read(String.t()) :: {PullRequest.t(), Comments.t()}
  def read(card) do
    {:ok, pull_request} = GitHost.pull_request(card)
    fact = fact(card, pull_request)
    {:ok, comments} = GitHost.discussion(card, fact.number)
    {fact, Comments.of(card, comments)}
  end

  defp fact(card, nil), do: %PullRequest{card: card}

  defp fact(card, %{number: nil, unlinked: unlinked}),
    do: %PullRequest{card: card, unlinked: unlinked}

  defp fact(card, pull_request),
    do: %PullRequest{
      card: card,
      number: pull_request.number,
      head: pull_request.head,
      ci: pull_request.ci,
      merged: pull_request.merged,
      behind: Map.get(pull_request, :behind),
      files: files(card, pull_request.number)
    }

  defp files(card, number) do
    {:ok, files} = GitHost.changed_files(card, number)
    files
  end
end
