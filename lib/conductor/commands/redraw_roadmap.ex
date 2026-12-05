defmodule Conductor.Commands.RedrawRoadmap do
  @moduledoc """
  Writes the newly drawn roadmap graph to the roadmap graph file on the roadmap branch of the roadmap repo, through the
  GitHost Adapter (conductor#73). The CommandPicker picks it when the dependencies of the open Cards change and the file
  on the branch does not hold the new graph yet. The write goes straight onto the branch, with no pull request and no
  merge, so master moves only for real work and no open Card pull request falls behind it (conductor#161). A revert
  on the branch undoes it.

  The config names the repo, the branch and the file (`config :conductor, :roadmap`). It asks the Authorizer first; only the system
  Scope and the Owner may redraw the roadmap.
  """

  use Conductor.Command, name: :redraw_roadmap, params: [card: "card", text: "text"]

  alias Conductor.Adapters.GitHost
  alias Conductor.Authorizer
  alias Conductor.Scope

  @title "Conductor redraws the roadmap graph from the dependencies of the open Cards"

  @doc "Writes `text` as the new roadmap graph file on the roadmap branch, when `scope` may redraw the roadmap."
  @spec run(Scope.t(), %{required(:text) => String.t(), optional(:card) => String.t()}) ::
          :ok | {:error, term()}
  def run(%Scope{} = scope, %{text: text}) do
    roadmap = Application.fetch_env!(:conductor, :roadmap)
    repo = Keyword.fetch!(roadmap, :repo)

    with :ok <- Authorizer.authorize(scope, :redraw_roadmap, repo),
         do:
           GitHost.write_file(
             repo,
             Keyword.fetch!(roadmap, :branch),
             Keyword.fetch!(roadmap, :path),
             text,
             @title
           )
  end
end
