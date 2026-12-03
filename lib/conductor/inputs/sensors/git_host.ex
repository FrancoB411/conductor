defmodule Conductor.Inputs.Sensors.GitHost do
  @moduledoc """
  Reads a Card (guides/architecture/modules.md, section 1): its text and labels, which it sends to the StateKeeper as a
  `Card` Fact, then its pull request, its CI result and the files it changes, which it sends as a `PullRequest` Fact.
  The text comes first, so the StateKeeper knows the Card's label before it reads a green pull request. It reads
  through the GitHost Adapter and changes nothing.
  """

  alias Conductor.Adapters.GitHost
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Runtime.StateKeeper

  @doc "Reads the text, the labels and the pull request of `card`, and sends them to the StateKeeper."
  @spec read(String.t()) :: :ok
  def read(card) do
    {:ok, text} = GitHost.card(card)

    :ok =
      StateKeeper.update(%Card{
        card: card,
        body: text.body,
        labels: text.labels,
        updated_at: text.updated_at
      })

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
      merged: pull_request.merged,
      files: files(card, pull_request.number)
    }

  defp files(card, number) do
    {:ok, files} = GitHost.changed_files(card, number)
    files
  end
end
