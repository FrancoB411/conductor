defmodule Conductor.Core.Facts do
  @moduledoc """
  Puts each Fact that a Sensor sends into the Facts of its Card (guides/architecture/loop-and-state.md, section 4). The
  StateKeeper keeps the Facts; this module calculates them, as pure functions.

  A `CodeReview` Fact is the newest code review of the Card (conductor#165); a Card with no review has no
  `:code_review` key. A `Shortcuts` Fact is the shortcut tags that the Card fixes, and the newest search for them
  (conductor#198); a Card that lists no tag and has no search has no `:shortcuts` key, so its Facts stay as before, and
  a Card that drops its list loses the key at the next read.

  A `PullRequest` Fact also updates the Card's `FailedCommits` (conductor#33). A Card with no failed commit has no
  `:failed_commits` key, so its Facts stay as before.

  A `Card` Fact also puts the Card's `:spec` Fact: the syntactic rules of the Card's spec that its text breaks
  (`Conductor.Core.CardSpec`, conductor#199), [] for none. The `SpecValid` Check reads it, and calls no module
  (guides/architecture/boundary.md, rule 13); the `spec-invalid` Stop names its rules.

  A `Comments` Fact is the Comments of the Owner and the TechLead on the Card and its pull request (conductor#57); a
  Card that the GitHost Sensor has not read yet has no `:comments` key.

  A `RunAgain` Fact puts the time of the newest request to run a Check again under that Check, in the Card's
  `:run_again` Fact (conductor#204). A Card with no such request has no `:run_again` key.

  After each Fact, the Card's `:approved` Fact records the Owner's approval when the move into Build comes
  (`Conductor.Core.Approval.approve/1`, conductor#84).
  """

  alias Conductor.Core.Approval
  alias Conductor.Core.CardSpec
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.FailedCommits
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.Shortcuts

  @typedoc "The Facts of one Card, by kind: the Checks read them."
  @type t :: %{
          optional(:card) => Card.t(),
          optional(:approved) => Card.t(),
          optional(:spec) => [String.t()],
          optional(:column) => String.t() | nil,
          optional(:pull_request) => PullRequest.t(),
          optional(:failed_commits) => FailedCommits.t(),
          optional(:code_review) => CodeReview.t(),
          optional(:shortcuts) => Shortcuts.t(),
          optional(:comments) => comments(),
          optional(:run_again) => %{module() => String.t()}
        }

  @typedoc "A Fact that a Sensor sends."
  @type fact ::
          Card.t()
          | Column.t()
          | PullRequest.t()
          | CodeReview.t()
          | Shortcuts.t()
          | comments()
          | run_again()

  @typedoc """
  A `Conductor.Core.Facts.RunAgain` Fact. This module names it by its fields `check` and `at`, which no other Fact has, so
  it stays within the limit of module dependencies.
  """
  @type run_again :: %{card: String.t(), check: module(), at: String.t()}

  @typedoc """
  A `Conductor.Core.Facts.Comments` Fact (conductor#57). This module names it by its field `comments`, which no other
  Fact has, so it stays within the limit of module dependencies.
  """
  @type comments :: %{card: String.t(), comments: [map()]}

  @doc """
  `facts` with `fact` put in by its kind, for a pull request its failed commits updated, and the Owner's approval
  recorded when the move into Build comes.
  """
  @spec put(t(), fact()) :: t()
  def put(facts, fact), do: facts |> put_fact(fact) |> Approval.approve()

  defp put_fact(facts, %Card{} = card),
    do: facts |> Map.put(:card, card) |> Map.put(:spec, CardSpec.problems(card.body))

  defp put_fact(facts, %Column{column: column}), do: Map.put(facts, :column, column)

  defp put_fact(facts, %CodeReview{} = review), do: Map.put(facts, :code_review, review)

  defp put_fact(facts, %{comments: _comments} = comments), do: Map.put(facts, :comments, comments)

  defp put_fact(facts, %Shortcuts{listed: [], search: nil}), do: Map.delete(facts, :shortcuts)

  defp put_fact(facts, %Shortcuts{} = shortcuts), do: Map.put(facts, :shortcuts, shortcuts)

  defp put_fact(facts, %{check: check, at: at}),
    do: Map.update(facts, :run_again, %{check => at}, &Map.put(&1, check, at))

  defp put_fact(facts, %PullRequest{} = pull_request) do
    facts = Map.put(facts, :pull_request, pull_request)

    case FailedCommits.record(facts[:failed_commits], pull_request) do
      %FailedCommits{heads: []} -> Map.delete(facts, :failed_commits)
      failed -> Map.put(facts, :failed_commits, failed)
    end
  end

  @doc "The commits of the Card's pull request on which CI failed, oldest first: an empty list for none."
  @spec failed_commits(t()) :: [String.t()]
  def failed_commits(%{failed_commits: %FailedCommits{heads: heads}}), do: heads
  def failed_commits(_facts), do: []
end
