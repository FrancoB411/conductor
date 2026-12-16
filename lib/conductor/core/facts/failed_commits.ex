defmodule Conductor.Core.Facts.FailedCommits do
  @moduledoc """
  The commits of a Card's pull request on which CI failed, oldest first (conductor#33). The StateKeeper records it from
  each `PullRequest` Fact, and the CommandPicker picks the FreshStart from it (guides/architecture/card-lifecycle.md,
  "The Fresh Start"). A commit counts once, however many reconciles read its failure. A new pull request starts the list
  again, so the list holds the commits of one pull request only. A pull request with no commit adds nothing: the Fresh
  Start names the newest failed commit (conductor#473).
  """

  alias Conductor.Core.Facts.PullRequest

  @type t :: %__MODULE__{number: pos_integer() | nil, heads: [String.t()]}

  defstruct number: nil, heads: []

  # The combined CI states of the GitHost that mean CI failed on the commit.
  @failed ~w(failure error)

  @doc "`failed` with the newest commit of `pull_request` added when CI failed on it. `failed` may be nil."
  @spec record(t() | nil, PullRequest.t()) :: t()
  def record(%__MODULE__{number: number, heads: heads} = failed, %PullRequest{
        number: number,
        head: head,
        ci: ci
      })
      when ci in @failed and is_binary(head),
      do: if(head in heads, do: failed, else: %{failed | heads: heads ++ [head]})

  def record(%__MODULE__{number: number} = failed, %PullRequest{number: number}), do: failed

  def record(_failed, %PullRequest{number: number} = pull_request),
    do: record(%__MODULE__{number: number}, pull_request)
end
