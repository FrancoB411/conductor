defmodule Conductor.Commands.RedrawRoadmap do
  @moduledoc """
  Writes the newly drawn roadmap graph to the roadmap graph file of the roadmap repo, through a pull request of the
  GitHost Adapter that the Git host merges when its checks pass (conductor#73). The CommandPicker picks it when the
  dependencies of the open Cards change and the file on master does not hold the new graph yet. CI skips its checks
  for a diff of text only, so the change merges green, and a revert undoes it.

  The config names the repo and the file (`config :conductor, :roadmap`). It asks the Authorizer first; only the system
  Scope and the Owner may redraw the roadmap.
  """

  use Conductor.Command

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @title "Conductor redraws the roadmap graph from the dependencies of the open Cards"

  @doc "Proposes `text` as the new roadmap graph file, when `scope` may redraw the roadmap."
  @spec run(Scope.t(), %{required(:text) => String.t(), optional(:card) => String.t()}) ::
          :ok | {:error, term()}
  def run(%Scope{} = scope, %{text: text}) do
    roadmap = Application.fetch_env!(:conductor, :roadmap)
    repo = Keyword.fetch!(roadmap, :repo)

    with :ok <- Authorizer.authorize(scope, :redraw_roadmap, repo),
         do: GitHost.propose_file(repo, Keyword.fetch!(roadmap, :path), text, @title)
  end
end
