defmodule Conductor.Core.Facts.FailedCommits do
  @moduledoc """
  The commits of a Card's pull request on which CI failed, oldest first (conductor#33). The CommandPicker picks the
  FreshStart from it (guides/architecture/card-lifecycle.md, "The Fresh Start").

  Gitea is its one source (conductor#544): each `PullRequest` Fact whose CI failed carries the list that the GitHost
  read from the commit statuses of the pull request (`failed`), and the list replaces the earlier one. So an empty
  start of Conductor gives the same list as a warm one, and a commit that failed while Conductor was down counts.
  A Fact with no list, while CI passes or runs, holds the list of the same pull request until the next red read. A
  new pull request starts the list again, so the list holds the commits of one pull request only.

  Its red states are `failure` and `error`: the GitHost reads the list while CI on the newest commit has one of them
  (`Conductor.Core.Lifecycle.Checks.CIEnded` names them).
  """

  alias Conductor.Core.Facts.PullRequest

  @type t :: %__MODULE__{number: pos_integer() | nil, heads: [String.t()]}

  defstruct number: nil, heads: []

  @doc """
  The failed commits after the read `pull_request`: the list that the Fact carries, or `failed` when the Fact carries
  none and names the same pull request. `failed` may be nil.
  """
  @spec record(t() | nil, PullRequest.t()) :: t()
  def record(_failed, %PullRequest{number: number, failed: heads}) when is_list(heads),
    do: %__MODULE__{number: number, heads: heads}

  def record(%__MODULE__{number: number} = failed, %PullRequest{number: number}), do: failed

  def record(_failed, %PullRequest{number: number}), do: %__MODULE__{number: number}
end
