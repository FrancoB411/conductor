defmodule Conductor.Runtime.StateKeeperTest do
  @moduledoc """
  The StateKeeper records the Facts of each Card in memory, and keeps no copy of them (conductor#545): after a restart
  it reads each Card from Gitea again, and the first walk of each Card publishes its `CardChanged`.
  """

  # Not async: the StateKeeper is a named process, and it writes to the shared sandbox.
  use Conductor.DataCase, async: false

  import Conductor.Test.CommandRuns, only: [log: 3, log: 4]

  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.Comments
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.Engineers
  alias Conductor.Core.Facts.FailedCommits
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.RequiredChecksReported
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  setup do
    {:ok, card: "conductor##{System.unique_integer([:positive])}"}
  end

  defp restart do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
    :ok
  end

  # conductor#165: the GitHost Sensor reads the code review again on each pass.
  test "the code review is a Fact of the Card", %{card: card} do
    review = %CodeReview{card: card, commit: "c0ffee1", round: 1, verdict: "pass"}
    :ok = StateKeeper.update(%Column{card: card, column: "Review"})
    :ok = StateKeeper.update(review)

    assert StateKeeperReads.facts(card).code_review == review
  end

  # conductor#57: a restart sends no notice for a Comment that the first read after it finds, and one for each new
  # Comment after that read (conductor#545: the StateKeeper starts with no Card).
  describe "the Comments of a Card (conductor#57)" do
    test "a restart notifies only a Comment that comes after the first read", %{card: card} do
      comments = %Comments{card: card, comments: [%{id: 41, body: "Go.", on: :card}]}

      read = fn comments ->
        for fact <- facts_in_build(card) ++ [comments], do: :ok = StateKeeper.update(fact)
      end

      read.(comments)
      restart()
      read.(comments)
      assert notices(card) == []

      new = %{id: 42, body: "Rename it.", on: :pull_request}
      :ok = StateKeeper.update(%{comments | comments: comments.comments ++ [new]})
      assert notices(card) == ["#{card}:input:comment:42"]
    end

    # The fingerprint of each notice that ObanUniqueJob keeps for `card`.
    defp notices(card) do
      import Ecto.Query, only: [from: 2]

      for %{"card" => ^card, "command" => "notify_engineer", "fingerprint" => fingerprint} <-
            Repo.all(from(job in Oban.Job, order_by: job.id, select: job.args)),
          do: fingerprint
    end

    # The Facts of a Card in Build whose text passes SpecValid, as the Board Sensor reads them.
    defp facts_in_build(card),
      do: [%Card{card: card, body: CardText.valid()}, %Column{card: card, column: "Build"}]
  end

  # conductor#408, scenario 2: a Card that the GitHost Sensor did not read the required checks of fails the Check
  # closed, so the walk names no merge until that read.
  test "a Card with no required checks Fact gets a walk that names no merge" do
    text = %Card{card: "c#1", body: CardText.valid(), labels: ["Building"]}
    open = %PullRequest{card: "c#1", number: 7, head: "a", ci: "success", ci_commit: "a"}

    # The Board Sensor sends the Card's text before its column, so the Owner's move approves the Card (conductor#560).
    facts =
      Enum.reduce([text, %Column{card: "c#1", column: "Review"}, open], %{}, &Facts.put(&2, &1))

    refute Map.has_key?(facts, :required_checks)
    assert RequiredChecksReported.check(facts) == :wait

    {walk, _results} = Lifecycle.walk("c#1", facts, %{})
    assert %{stage: :build, fix: nil, check: RequiredChecksReported} = walk
  end

  test "a call for the time before the first Clock Fact fails the caller, and the StateKeeper keeps running (conductor#203)" do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, keeper} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    assert_raise RuntimeError, ~r/no Clock Fact yet/, fn -> StateKeeper.now() end
    assert Process.whereis(StateKeeper) == keeper
  end

  # conductor#171, conductor#545: a merge read while Conductor was down leaves the Card in Build on the Board. The
  # StateKeeper starts with no Card, so the first walk of the Card after the start publishes its CardChanged, and the
  # CommandPicker moves the Card.
  test "after a restart, the first walk of a merged Card in Build publishes its CardChanged, once",
       %{
         card: card
       } do
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    restart()
    :ok = StateKeeperReads.subscribe_to_events()

    :ok = StateKeeper.update(%Card{card: card})

    :ok =
      StateKeeper.update(%PullRequest{card: card, number: 7, head: "c1", ci: nil, merged: true})

    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    assert_received {:event, %CardChanged{card: ^card, stage: :done, column: "Build"}}
    flush_card_changed()

    # The next Fact of the same walk publishes no second CardChanged.
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    refute_received {:event, %CardChanged{}}
  end

  # Drops each CardChanged Event that the test process got, such as those of the walks before the first whole read.
  defp flush_card_changed do
    receive do
      {:event, %CardChanged{}} -> flush_card_changed()
    after
      0 -> :ok
    end
  end

  describe "the end of a Card's work (conductor#58)" do
    setup %{card: card} do
      :ok = StateKeeperReads.subscribe_to_events()

      # The Board Sensor sends the Card's text before its column, so the Owner's move approves the Card (conductor#560).
      :ok = StateKeeper.update(%Card{card: card})
      :ok = StateKeeper.update(%Column{card: card, column: "Review"})
      :ok
    end

    test "a Card that reaches Done with no Engineer known yet, as after a restart, ends its work when the Engineers Fact names its Engineer",
         %{card: card} do
      :ok =
        StateKeeper.update(%PullRequest{
          card: card,
          number: 7,
          head: "c1",
          ci: "success",
          merged: true
        })

      assert_received {:event, %WorkEnded{card: ^card, why: :done, engineer?: false}}

      :ok = StateKeeper.update(engineers([card]))
      assert_received {:event, %WorkEnded{card: ^card, why: :done, engineer?: true}}

      # The same Engineers again publish the Event again, found running after its work ended (conductor#464): the
      # CommandPicker picks the same fingerprint, so ObanUniqueJob runs one Stop Command.
      :ok = StateKeeper.update(engineers([card]))
      assert_received {:event, %WorkEnded{card: ^card, why: :done, engineer?: true, found?: true}}

      # Once the Engineer stopped, nothing more.
      :ok = StateKeeper.update(engineers([]))
      refute_received {:event, %WorkEnded{}}
    end

    test "a restart ends the work of a Card off the Board again, once the Board Sensor reads it",
         %{
           card: card
         } do
      :ok = StateKeeper.update(engineers([card]))
      :ok = StateKeeper.update(%Column{card: card, column: nil})
      assert_received {:event, %WorkEnded{card: ^card, why: :off_board, engineer?: true}}
      refute card in StateKeeper.cards_in(["Build", "Review"])

      # The StateKeeper starts with no Card (conductor#545): the running Engineer names a Card it does not hold, so the
      # Board Sensor reads the Card, and only that read ends the work (conductor#541).
      restart()
      :ok = StateKeeper.update(engineers([card]))
      refute_received {:event, %WorkEnded{}}
      assert card in StateKeeper.cards_in(["Build", "Review"])

      :ok = StateKeeper.update(%Column{card: card, column: nil})
      assert_received {:event, %WorkEnded{card: ^card, why: :off_board}}
    end

    test "a Card whose work goes on publishes no such Event", %{card: card} do
      :ok = StateKeeper.update(engineers([card]))
      :ok = StateKeeper.update(%Column{card: card, column: "Build"})
      refute_received {:event, %WorkEnded{}}
    end
  end

  describe "the failed commits (conductor#33)" do
    test "the same failed commit read on many reconciles publishes one Event", %{card: card} do
      :ok = StateKeeper.update(%Column{card: card, column: "Build"})

      # A text that passes SpecValid (conductor#199), so the walk reaches the Checks of the pull request.
      :ok = StateKeeper.update(%Card{card: card, body: CardText.valid()})

      # As the GitHost Sensor does, the required checks of each newest commit come before its pull request
      # (conductor#408).
      :ok = StateKeeper.update(%RequiredChecks{card: card, commit: "a"})

      :ok =
        StateKeeper.update(%PullRequest{
          card: card,
          number: 7,
          head: "a",
          ci: "failure",
          ci_commit: "a",
          # The failed commits that the GitHost read from the commit statuses on Gitea (conductor#544).
          failed: ["a"]
        })

      StateKeeperReads.subscribe_to_events()

      # A new commit while CI runs changes the walk: it stops with no fix (conductor#66).
      :ok = StateKeeper.update(%RequiredChecks{card: card, commit: "b"})

      :ok =
        StateKeeper.update(%PullRequest{
          card: card,
          number: 7,
          head: "b",
          ci: "pending",
          ci_commit: "b"
        })

      assert_received {:event, %{card: ^card, fix: nil, failed_commits: ["a"]}}

      for _tick <- 1..3,
          do:
            :ok =
              StateKeeper.update(%PullRequest{
                card: card,
                number: 7,
                head: "b",
                ci: "failure",
                ci_commit: "b",
                failed: ["a", "b"]
              })

      assert_received {:event, %{card: ^card, failed_commits: ["a", "b"]}}
      refute_received {:event, %{card: ^card}}
    end

    test "the failed commits are a Fact of the Card; a Card with none has no such Fact", %{
      card: card
    } do
      pull_request = %PullRequest{card: card, number: 7, head: "a", ci: "failure", failed: ["a"]}
      :ok = StateKeeper.update(%Column{card: card, column: "Build"})
      refute Map.has_key?(StateKeeperReads.facts(card), :failed_commits)

      :ok = StateKeeper.update(pull_request)

      assert StateKeeperReads.facts(card) == %{
               column: "Build",
               pull_request: pull_request,
               failed_commits: %FailedCommits{number: 7, heads: ["a"]}
             }
    end
  end

  describe "the grants of an Account (conductor#72)" do
    defp grant(account, count, expires_at) do
      {:ok, grant} =
        StateKeeper.grant(
          %{
            account: account,
            rule: "push_master",
            card: nil,
            count: count,
            line: "the tech lead may push the vault to master",
            granted_by: "the-owner",
            via: "terminal",
            expires_at: expires_at
          },
          100
        )

      grant
    end

    test "a grant ends when its time limit passes, at the first read after it" do
      account = "account-#{System.unique_integer([:positive])}"
      grant = grant(account, 2, 200)

      assert {[%{id: id}], []} = StateKeeper.live_grants(account, 199)
      assert id == grant.id
      assert {[], [%{ended_why: "time", ended_at: 200}]} = StateKeeper.live_grants(account, 200)
      assert StateKeeper.live_grants(account, 201) == {[], []}
    end

    test "the Owner's withdraw ends each live grant of the Account" do
      account = "account-#{System.unique_integer([:positive])}"
      grant(account, 1, 500)
      grant(account, 3, 500)

      assert [%{ended_why: "withdraw"}, %{ended_why: "withdraw"}] =
               StateKeeper.withdraw(account, 150)

      assert StateKeeper.live_grants(account, 160) == {[], []}
    end
  end

  defp engineers(cards),
    do: %Engineers{
      engineers: for(card <- cards, do: %Engineer{card: card, session: "card-" <> card})
    }

  # conductor#126: the API reads the time and the Card Fact from the StateKeeper.
  describe "the time and the Card Fact for the API (conductor#126)" do
    test "now/0 gives the time of the last Clock Fact, in Unix seconds" do
      :ok = StateKeeper.update_time(%Conductor.Core.Facts.Clock{now: ~U[2026-12-05 12:00:00Z]})
      assert StateKeeper.now() == DateTime.to_unix(~U[2026-12-05 12:00:00Z])

      :ok = StateKeeper.update_time(%Conductor.Core.Facts.Clock{now: ~U[2026-12-05 12:00:01Z]})
      assert StateKeeper.now() == DateTime.to_unix(~U[2026-12-05 12:00:01Z])
    end

    test "card/1 gives the last Card Fact with its label ids, or nil", %{card: card} do
      assert StateKeeper.card(card) == nil
      fact = %Card{card: card, labels: ["type/feature"], label_ids: %{"type/feature" => [7]}}
      :ok = StateKeeper.update(fact)
      assert StateKeeper.card(card) == fact
    end
  end

  # conductor#491: a Command that is done changes the Facts of its Card in the call that writes the Action log, so the
  # `card` query gives the new column before the Board Sensor reads the Card again (conductor#485,
  # Dendral-Platform#814).
  describe "a Command result is a Fact of its Card (conductor#491)" do
    setup do
      :ok = StateKeeper.update_time(%Conductor.Core.Facts.Clock{now: ~U[2026-12-16 17:00:00Z]})
    end

    test "a move that is done gives the card query its column at once", %{card: card} do
      :ok = StateKeeper.update(%Column{card: card, column: "Review"})

      assert log(card, "move_card", "done", %{"column" => "Build"}) == :ok
      assert StateKeeper.column(card) == "Build"
      assert [%{command: "move_card", result: "done"}] = elem(StateKeeper.actions_of(card), 1)

      assert log(card, "move_into_build", "done") == :ok
      assert StateKeeper.column(card) == "Build"
    end

    test "a put in Draft that is done gives a Card on no column the column Draft", %{card: card} do
      assert StateKeeper.column(card) == :unknown
      assert log(card, "put_in_draft", "done") == :ok
      assert StateKeeper.column(card) == "Draft"
    end

    test "a merge or a move that found the Card on no column gives the column Draft", %{
      card: card
    } do
      :ok = StateKeeper.update(%Column{card: card, column: "Review"})

      assert log(card, "merge_pull_request", "stopped: :not_on_board", %{"head" => "c0ffee1"}) ==
               :ok

      assert StateKeeper.column(card) == "Draft"
    end

    test "a run that failed or stopped changes no column, and the Board Sensor's next read still wins",
         %{card: card} do
      :ok = StateKeeper.update(%Column{card: card, column: "Review"})

      assert log(card, "move_card", "failed: :timeout", %{"column" => "Build"}) == :ok
      assert log(card, "put_in_draft", ~s[stopped: {:on_board, "Review"}]) == :ok
      assert StateKeeper.column(card) == "Review"

      assert log(card, "move_card", "done", %{"column" => "Done"}) == :ok
      :ok = StateKeeper.update(%Column{card: card, column: "Build"})
      assert StateKeeper.column(card) == "Build"
    end
  end
end
