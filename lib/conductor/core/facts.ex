defmodule Conductor.Core.Facts do
  @moduledoc """
  Puts each Fact that a Sensor sends into the Facts of its Card (guides/architecture/loop-and-state.md, section 4). The
  StateKeeper keeps the Facts; this module calculates them, as pure functions.

  A `PullRequest` Fact also updates the Card's `FailedCommits` (conductor#33). A Card with no failed commit has no
  `:failed_commits` key, so its Facts stay as before.
  """

  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.FailedCommits
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Lifecycle

  @typedoc "A Fact that a Sensor sends."
  @type fact :: Column.t() | PullRequest.t()

  @doc "`facts` with `fact` put in by its kind, and, for a pull request, its failed commits updated."
  @spec put(Lifecycle.facts(), fact()) :: Lifecycle.facts()
  def put(facts, %Column{column: column}), do: Map.put(facts, :column, column)

  def put(facts, %PullRequest{} = pull_request) do
    facts = Map.put(facts, :pull_request, pull_request)

    case FailedCommits.record(facts[:failed_commits], pull_request) do
      %FailedCommits{heads: []} -> Map.delete(facts, :failed_commits)
      failed -> Map.put(facts, :failed_commits, failed)
    end
  end

  @doc "The commits of the Card's pull request on which CI failed, oldest first: an empty list for none."
  @spec failed_commits(Lifecycle.facts()) :: [String.t()]
  def failed_commits(%{failed_commits: %FailedCommits{heads: heads}}), do: heads
  def failed_commits(_facts), do: []
end
