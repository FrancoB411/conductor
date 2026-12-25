defmodule Conductor.Test.CoreGenerators do
  @moduledoc """
  StreamData generators of real-shaped Facts for the laws of `Conductor.Core` (docs/laws/core.md, "Generators for
  card 135"; conductor#408).

  `history/0` gives a Card, its Facts and the saved results of its earlier walks, as the StateKeeper holds them: it
  puts each generated Fact with `Conductor.Core.Facts.put/2`, and walks after each put with the saved results of the
  walk before (`state_keeper.ex`, `record/2`; docs/laws/core.md, Law 1.1.2). So a property over `history/0` holds for
  any Facts and any earlier history.

  Each Fact draws from a small pool, so heads, CI commits, reviews and required checks often name the same commit, and
  the walks reach every Stage and the merge. `fact/0` gives one Fact of any kind; the other generators give one kind.
  """

  # Its own top-level boundary: only the tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Core, Conductor.Test.CardText],
    exports: []

  import ExUnitProperties, only: [gen: 2]
  import StreamData

  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Blockers
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Core.Facts.RunAgain
  alias Conductor.Core.Lifecycle
  alias Conductor.Test.CardText

  @card "conductor#408"
  # Three commits of 7 hex signs: the newest commit, an older one, and a third.
  @commits ["a1b2c3d", "0f9e8d7", "5a5a5a5"]
  @checks ["PR QA / test (pull_request)", "PR QA / laws (pull_request)"]
  @irreversible "change/irreversible"
  # The times of the requests to run a Check again, and of the requests that a review answers.
  @times ["2026-12-09T10:00:00Z", "2026-12-09T11:00:00Z"]
  # A Card text whose Definition of Done names a smoke test (conductor#514).
  @smoke_text CardText.valid(put: %{"Success Criteria" => "- It runs live. Test: smoke"})

  @doc "The Card of every generated Fact: one Card, so all the Facts of a history are its Facts."
  @spec card() :: String.t()
  def card, do: @card

  @doc """
  A Card, its Facts and the saved results of its walks: `{card, facts, saved}`. It puts one Fact of each kind, in the
  order the Sensors send them, then up to 12 Facts of any kind, in turn. It walks after each put with the saved results
  of the walk before, as the StateKeeper does.

  In one history of three, the first Facts are those of a reversible Card in Review whose newest commit passed CI,
  every required check and the code review (`ready/0`). So many walks reach the merge, and the later Facts change one
  part of that state or another.
  """
  @spec history() :: StreamData.t({String.t(), Facts.t(), Lifecycle.results()})
  def history do
    gen all(
          first <-
            frequency([
              {2,
               fixed_list([
                 blockers(),
                 card_fact(),
                 column(),
                 pull_request(),
                 required_checks(),
                 code_review()
               ])},
              {1, ready()}
            ]),
          later <- list_of(fact(), max_length: 12)
        ) do
      facts = first ++ later

      {facts, saved} =
        Enum.reduce(facts, {%{}, %{}}, fn fact, {facts, saved} ->
          facts = Facts.put(facts, fact)
          {_walk, saved} = Lifecycle.walk(@card, facts, saved)
          {facts, saved}
        end)

      {@card, facts, saved}
    end
  end

  @doc """
  The Facts of a reversible Card in Review whose newest commit, one of the pool, passed CI, every required check and the
  code review, with no blocker: the walk of these Facts names the merge.
  """
  @spec ready() :: StreamData.t([struct()])
  def ready do
    gen all(head <- member_of(@commits)) do
      [
        %Blockers{card: @card, open: []},
        %Card{card: @card, body: CardText.valid(), labels: ["Building"]},
        %Column{card: @card, column: "Review"},
        %PullRequest{
          card: @card,
          number: 1,
          head: head,
          ci: "success",
          ci_commit: head,
          title: "The Card's change",
          mergeable: true
        },
        %RequiredChecks{card: @card, commit: head, required: @checks, reported: @checks},
        %CodeReview{card: @card, commit: head, round: 1, verdict: "pass"}
      ]
    end
  end

  @doc "One Fact of any kind that the Checks of the walk read."
  @spec fact() :: StreamData.t(struct())
  def fact do
    frequency([
      {3, column()},
      {2, card_fact()},
      {5, pull_request()},
      {3, required_checks()},
      {3, code_review()},
      {1, blockers()},
      {1, run_again()}
    ])
  end

  @doc "The Board column of the Card: one of the four, or nil (off the Board)."
  @spec column() :: StreamData.t(Column.t())
  def column do
    gen all(column <- column_name()) do
      %Column{card: @card, column: column}
    end
  end

  @doc "The name of a Board column: one of the four, or nil (off the Board)."
  @spec column_name() :: StreamData.t(String.t() | nil)
  def column_name,
    do:
      frequency([
        {4, member_of(["Build", "Review", "Done"])},
        {1, member_of(["Draft", nil])}
      ])

  @doc """
  The `Card` Fact: a text that passes the rules, one that also names a smoke test (conductor#514), or an empty one,
  with or without the Irreversible label.
  """
  @spec card_fact() :: StreamData.t(Card.t())
  def card_fact do
    gen all(
          body <-
            frequency([
              {4, constant(CardText.valid())},
              {2, constant(@smoke_text)},
              {1, constant("")}
            ]),
          labels <-
            frequency([
              {4, member_of([["Building"], []])},
              {1, member_of([[@irreversible], ["Building", @irreversible]])}
            ])
        ) do
      %Card{card: @card, body: body, labels: labels}
    end
  end

  @doc """
  The `PullRequest` Fact: no pull request, or one with a head, a CI result, the commit of that result, merged or not,
  and the fields of conductor#122 (title, mergeable, behind) set, nil or bad. A merged one may name its merge commit,
  with any combined state of its statuses and red statuses (conductor#514).
  """
  @spec pull_request() :: StreamData.t(PullRequest.t())
  def pull_request do
    open =
      gen all(fields <- open_pull_request_fields(), merge <- merge_fields()) do
        fields = %{fields | ci_commit: ci_commit(fields)} |> Map.put(:card, @card)
        fields = if fields.merged, do: Map.merge(fields, merge), else: fields
        struct!(PullRequest, fields)
      end

    frequency([{1, constant(%PullRequest{card: @card})}, {8, open}])
  end

  # The fields of an open or merged pull request; `ci_commit: :head` stands for its own head.
  defp open_pull_request_fields do
    fixed_map(%{
      number: member_of([1, 2]),
      head: frequency([{6, member_of(@commits)}, {1, constant(nil)}]),
      ci: member_of(["success", "success", "failure", "error", "pending", nil]),
      ci_commit: frequency([{4, constant(:head)}, {2, member_of(@commits)}, {1, constant(nil)}]),
      merged: frequency([{5, constant(false)}, {1, constant(true)}]),
      title:
        frequency([
          {4, member_of(["The Card's change", nil])},
          {1, constant("WIP: the Card's change")}
        ]),
      mergeable: frequency([{4, member_of([true, nil])}, {1, constant(false)}]),
      behind: frequency([{4, constant(nil)}, {1, constant("9999999")}])
    })
  end

  @doc """
  The fields of a merge commit on master (conductor#514): none, or a commit with any combined state of its statuses,
  and the red statuses.
  """
  @spec merge_fields() :: StreamData.t(map())
  def merge_fields do
    gen all(
          commit <- frequency([{4, constant("merge-1")}, {1, constant(nil)}]),
          ci <- member_of(["success", "failure", "error", "pending", nil]),
          failed <- member_of([[], ["verify-app"]])
        ) do
      %{merge_commit: commit, merge_ci: ci, merge_failed: failed}
    end
  end

  # `:head` stands for the head of the same pull request: CI reported on the newest commit.
  defp ci_commit(%{ci_commit: :head, head: head}), do: head
  defp ci_commit(%{ci_commit: commit}), do: commit

  @doc "The `RequiredChecks` Fact: the checks that master requires and those that reported on a commit."
  @spec required_checks() :: StreamData.t(RequiredChecks.t())
  def required_checks do
    gen all(
          commit <- frequency([{6, member_of(@commits)}, {1, constant(nil)}]),
          required <- member_of([@checks, [hd(@checks)], []]),
          reported <- frequency([{3, constant(@checks)}, {1, member_of([[hd(@checks)], []])}])
        ) do
      %RequiredChecks{card: @card, commit: commit, required: required, reported: reported}
    end
  end

  @doc """
  The `CodeReview` Fact: a review of one of the commits, with a verdict of `pass`, `fail` or `stop`; in one of four, it
  answers a request to run `CodeReviewPassed` again, at one of the times of `run_again/0` (conductor#473).
  """
  @spec code_review() :: StreamData.t(CodeReview.t())
  def code_review do
    gen all(
          commit <- member_of(@commits),
          verdict <- member_of(["pass", "pass", "fail", "stop"]),
          round <- member_of([1, 2, 3]),
          again <- frequency([{3, constant(nil)}, {1, member_of(@times)}])
        ) do
      %CodeReview{card: @card, commit: commit, round: round, verdict: verdict, again: again}
    end
  end

  @doc "The `Blockers` Fact: no open blocker, or one."
  @spec blockers() :: StreamData.t(Blockers.t())
  def blockers do
    gen all(open <- frequency([{5, constant([])}, {1, constant([%{card: "conductor#1"}])}])) do
      %Blockers{card: @card, open: open}
    end
  end

  @doc "A request to run a Check of the walk again (conductor#204), at one of two times."
  @spec run_again() :: StreamData.t(RunAgain.t())
  def run_again do
    gen all(
          check <- member_of(Lifecycle.checks()),
          at <- member_of(@times)
        ) do
      %RunAgain{card: @card, check: check, at: at}
    end
  end
end
