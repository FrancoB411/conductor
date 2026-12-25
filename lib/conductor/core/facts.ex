defmodule Conductor.Core.Facts do
  @moduledoc """
  Puts each Fact that a Sensor sends into the Facts of its Card (guides/architecture/loop-and-state.md, section 4). The
  StateKeeper keeps the Facts; this module calculates them, as pure functions.

  A `CodeReview` Fact is the newest code review of the Card (conductor#165); a Card with no review has no
  `:code_review` key. A `Shortcuts` Fact is the shortcut tags that the Card fixes, and the newest search for them
  (conductor#198); a Card that lists no tag and has no search has no `:shortcuts` key, so its Facts stay as before, and
  a Card that drops its list loses the key at the next read.

  A `PullRequest` Fact also updates the Card's `FailedCommits` (conductor#33) from the failed commits that it read from
  Gitea (conductor#544). A Card with no failed commit has no `:failed_commits` key, so its Facts stay as before.

  A `Card` Fact also puts the Card's `:spec` Fact: the syntactic rules of the Card's spec that its text breaks
  (`Conductor.Core.CardSpec`, conductor#199), [] for none. The `SpecValid` Check reads it, and calls no module
  (guides/architecture/boundary.md, rule 13); the `spec-invalid` Stop names its rules. It also puts `:smoke`, true,
  when the Card's text names a smoke test (`Conductor.Core.CardSpec.smoke?/1`, conductor#514), for the `Shipped`
  Check; a Card with no smoke test has no `:smoke` key, so its Facts stay as before.

  An `Epic` Fact is the Epic that the Card names, its Feature, and the Epic test on the newest commit of the Card's
  pull request (conductor#201). A Card of no Epic has no `:epic` key, so its Facts stay as before. A Feature that is
  not well formed puts its problems in the Card's `:spec` Fact, so `SpecValid` fails each Card of that Epic.

  A `Comments` Fact is the Comments of the Owner and the TechLead on the Card and its pull request (conductor#57); a
  Card that the GitHost Sensor has not read yet has no `:comments` key.

  An `Unanswered` Fact is the Comments that the Card's Engineer has not answered (conductor#696). A Card with none has no
  `:unanswered` key, so its Facts stay as before.

  A `Blockers` Fact puts the open Cards that the Card waits on as its `:blockers` Fact, [] for none (conductor#122). A
  `RequiredChecks` Fact puts the checks that master requires and those that reported on the newest commit as its
  `:required_checks` Fact (conductor#122). A Card that the GitHost Sensor has not read since conductor#122 has neither
  key, and the Checks that read them pass it.

  A `RunAgain` Fact puts the time of the newest request to run a Check again under that Check, in the Card's
  `:run_again` Fact (conductor#204). A Card with no such request has no `:run_again` key. A `CodeReview` Fact that
  answers the request to run `CodeReviewPassed` again, by its time, ends that request (conductor#473): a later review
  that answers no request does not wake it again. A request with no other Check leaves no `:run_again` key.

  An approval marker Fact is the newest approval of the Card and the changes reported after it, from Conductor's
  comments (`Conductor.Core.Approval.marker/3`, conductor#543). The Card keeps it as its `:approval_marker` Fact.

  After each Fact, the Card's `:approved` Fact records the Owner's approval when the move into Build comes
  (`Conductor.Core.Approval.approve/1`, conductor#84): the approved inputs, from the approval marker once it counts.
  `:withdrawn` holds the key of an approval marker that a read of the Card in Draft withdrew.

  `:irreversible` is true when the Card has or ever had the Irreversible label
  (`Conductor.Core.Approval.irreversible?/1`, conductor#759), for the Check `Reversible`, which calls no module. A Card
  that never had it has no `:irreversible` key, so its Facts stay as before.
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
          optional(:approved) => Approval.inputs(),
          optional(:approval_marker) => Approval.marker(),
          optional(:withdrawn) => String.t(),
          optional(:irreversible) => true,
          optional(:spec) => [String.t()],
          optional(:smoke) => true,
          optional(:column) => String.t() | nil,
          optional(:pull_request) => PullRequest.t(),
          optional(:failed_commits) => FailedCommits.t(),
          optional(:code_review) => CodeReview.t(),
          optional(:shortcuts) => Shortcuts.t(),
          optional(:epic) => epic(),
          optional(:comments) => comments(),
          optional(:unanswered) => unanswered(),
          optional(:run_again) => %{module() => String.t()},
          optional(:blockers) => [blocker()],
          optional(:required_checks) => required_checks()
        }

  @typedoc "A Fact that a Sensor sends."
  @type fact ::
          Card.t()
          | Column.t()
          | PullRequest.t()
          | CodeReview.t()
          | Shortcuts.t()
          | epic()
          | comments()
          | unanswered()
          | run_again()
          | blockers()
          | required_checks()
          | Approval.marker()

  @typedoc """
  A `Conductor.Core.Facts.Blockers` Fact (conductor#122). This module names it by its field `open`, which no other Fact
  has, so it stays within the limit of module dependencies.
  """
  @type blockers :: %{
          required(:card) => String.t(),
          required(:open) => [blocker()],
          optional(atom()) => term()
        }

  @typedoc "One open Card that a Card waits on, named by its `card`; `Conductor.Core.Facts.Blockers` gives its fields."
  @type blocker :: %{required(:card) => String.t(), optional(atom()) => term()}

  @typedoc """
  A `Conductor.Core.Facts.RequiredChecks` Fact (conductor#122). This module names it by its fields `required` and
  `reported`, which no other Fact has, so it stays within the limit of module dependencies.
  """
  @type required_checks :: %{
          required(:card) => String.t(),
          required(:commit) => String.t() | nil,
          required(:required) => [String.t()],
          required(:reported) => [String.t()],
          optional(atom()) => term()
        }

  @typedoc """
  A `Conductor.Core.Facts.RunAgain` Fact. This module names it by its fields `check` and `at`, which no other Fact has, so
  it stays within the limit of module dependencies.
  """
  @type run_again :: %{card: String.t(), check: module(), at: String.t()}

  @typedoc """
  A `Conductor.Core.Facts.Epic` Fact (conductor#201). This module names it by its field `scenarios`, which no other
  Fact has, so it stays within the limit of module dependencies.
  """
  @type epic :: %{
          required(:card) => String.t(),
          required(:epic) => String.t() | nil,
          required(:scenarios) => list() | nil,
          required(:problems) => [String.t()],
          optional(atom()) => term()
        }

  @typedoc """
  A `Conductor.Core.Facts.Comments` Fact (conductor#57). This module names it by its field `comments`, which no other
  Fact has, so it stays within the limit of module dependencies.
  """
  @type comments :: %{card: String.t(), comments: [map()]}

  @typedoc """
  A `Conductor.Core.Facts.Unanswered` Fact (conductor#696). This module names it by its fields `untold` and `told`, which
  no other Fact has, so it stays within the limit of module dependencies.
  """
  @type unanswered :: %{
          required(:card) => String.t(),
          required(:untold) => [String.t()],
          required(:told) => [String.t()],
          optional(atom()) => term()
        }

  @doc """
  `facts` with `fact` put in by its kind, for a pull request its failed commits updated, and the Owner's approval
  recorded when the move into Build comes.
  """
  @spec put(t(), fact()) :: t()
  def put(facts, fact),
    do: facts |> put_fact(fact) |> Approval.approve() |> put_irreversible()

  # `:irreversible` true once the Card had the Irreversible label, and no such key otherwise (conductor#759).
  defp put_irreversible(facts) do
    if Approval.irreversible?(facts),
      do: Map.put(facts, :irreversible, true),
      else: Map.delete(facts, :irreversible)
  end

  defp put_fact(facts, %Card{} = card),
    do: facts |> Map.put(:card, card) |> put_spec() |> put_smoke()

  defp put_fact(facts, %{epic: nil, scenarios: _scenarios}),
    do: facts |> Map.delete(:epic) |> put_spec()

  defp put_fact(facts, %{epic: _epic, scenarios: _scenarios} = epic),
    do: facts |> Map.put(:epic, epic) |> put_spec()

  defp put_fact(facts, %Column{column: column}), do: Map.put(facts, :column, column)

  defp put_fact(facts, %CodeReview{} = review),
    do: facts |> Map.put(:code_review, review) |> answered(review)

  defp put_fact(facts, %{comments: _comments} = comments), do: Map.put(facts, :comments, comments)

  defp put_fact(facts, %{untold: [], told: []}), do: Map.delete(facts, :unanswered)

  defp put_fact(facts, %{untold: _untold, told: _told} = unanswered),
    do: Map.put(facts, :unanswered, unanswered)

  defp put_fact(facts, %Shortcuts{listed: [], search: nil}), do: Map.delete(facts, :shortcuts)

  defp put_fact(facts, %Shortcuts{} = shortcuts), do: Map.put(facts, :shortcuts, shortcuts)

  defp put_fact(facts, %{card: _card, open: open}), do: Map.put(facts, :blockers, open)

  # The approval marker Fact, named by its fields `approval` and `reported`, which no other Fact has (conductor#543).
  defp put_fact(facts, %{approval: _approval, reported: _reported} = marker),
    do: Map.put(facts, :approval_marker, marker)

  defp put_fact(facts, %{required: _required, reported: _reported} = checks),
    do: Map.put(facts, :required_checks, checks)

  defp put_fact(facts, %{check: check, at: at}),
    do: Map.update(facts, :run_again, %{check => at}, &Map.put(&1, check, at))

  defp put_fact(facts, %PullRequest{} = pull_request) do
    facts = Map.put(facts, :pull_request, pull_request)

    case FailedCommits.record(facts[:failed_commits], pull_request) do
      %FailedCommits{heads: []} -> Map.delete(facts, :failed_commits)
      failed -> Map.put(facts, :failed_commits, failed)
    end
  end

  # A review that answers the request to run CodeReviewPassed again ends that request (conductor#473).
  defp answered(%{run_again: run_again} = facts, review) do
    case CodeReview.unanswered(run_again, review) do
      none when none == %{} -> Map.delete(facts, :run_again)
      rest -> Map.put(facts, :run_again, rest)
    end
  end

  defp answered(facts, _review), do: facts

  # The rules that the Card's text breaks, and those that the Feature of its Epic breaks (conductor#201).
  defp put_spec(%{card: %Card{body: body}} = facts) do
    epic = if facts[:epic], do: facts.epic.problems, else: []
    Map.put(facts, :spec, CardSpec.problems(body) ++ epic)
  end

  defp put_spec(facts), do: facts

  # `:smoke` true when the text of the Card names a smoke test, and no `:smoke` key otherwise (conductor#514).
  defp put_smoke(%{card: %Card{body: body}} = facts) do
    if CardSpec.smoke?(body), do: Map.put(facts, :smoke, true), else: Map.delete(facts, :smoke)
  end

  @doc "The commits of the Card's pull request on which CI failed, oldest first: an empty list for none."
  @spec failed_commits(t()) :: [String.t()]
  def failed_commits(%{failed_commits: %FailedCommits{heads: heads}}), do: heads
  def failed_commits(_facts), do: []

  @doc """
  The Owner steps of the Card's red newest commit, one line each, when every failed job of it names one
  (`Conductor.Core.Facts.PullRequest.with_failed_jobs/2`, conductor#674): then CI waits on the Owner, not on the Engineer. nil while CI
  passes or runs, and when a failed job names no Owner step.
  """
  @spec owner_step(t()) :: String.t() | nil
  def owner_step(%{pull_request: %PullRequest{owner_step: step}}), do: step

  def owner_step(_facts), do: nil

  @doc "The newest commit of the Card's pull request: nil before the Card has one."
  @spec head(t()) :: String.t() | nil
  def head(%{pull_request: %{head: head}}), do: head
  def head(_facts), do: nil

  @typedoc """
  The Card text (`card_text`, nil before the GitHost Sensor reads the Card), and the Epic of its milestone with the text of
  its Feature (`epic` and `feature`, both nil for a Card of no Epic).
  """
  @type card_text_and_epic :: %{
          card_text: String.t() | nil,
          epic: String.t() | nil,
          feature: String.t() | nil
        }

  @doc """
  The Card text and the Epic of the Card, from its `Card` and `Epic` Facts, for each Command that the Card's Engineer
  or its review reads them in (conductor#526). So the Command reads the text that the Checks passed, and reads no
  Card and no milestone from the GitHost (guides/architecture/boundary.md, rule 4). An Epic whose Feature the Sensor
  could not read gives no Epic, as a Card of no Epic.
  """
  @spec card_text_and_epic(t()) :: card_text_and_epic()
  def card_text_and_epic(facts) do
    {epic, feature} =
      case facts do
        %{epic: %{epic: epic, feature: feature}} when is_binary(epic) and is_binary(feature) ->
          {epic, feature}

        _none ->
          {nil, nil}
      end

    %{card_text: card_text(facts), epic: epic, feature: feature}
  end

  defp card_text(%{card: %Card{body: body}}), do: body
  defp card_text(_facts), do: nil
end
