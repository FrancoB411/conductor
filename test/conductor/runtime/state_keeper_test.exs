defmodule Conductor.Runtime.StateKeeperTest do
  @moduledoc """
  The StateKeeper keeps one row of `card_states` for each open Card (dendral/conductor#37): it writes the row when the
  Card's Facts change, and deletes it when the Card reaches Done.
  """

  # Not async: the StateKeeper is a named process, and it writes to the shared sandbox.
  use Conductor.DataCase, async: false

  import Conductor.Test.CommandRuns, only: [log: 3, log: 4]

  alias Conductor.Core.Approval
  alias Conductor.Core.CardSpec
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts.Blockers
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
  alias Conductor.Runtime.EventBus
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.Storage.CardState
  alias Conductor.StateKeeperReads
  alias Conductor.Test.CardText

  setup do
    {:ok, card: "conductor##{System.unique_integer([:positive])}"}
  end

  test "a change of Facts writes the Card's row", %{card: card} do
    pull_request = %PullRequest{card: card, number: 7, head: "c0ffee1", ci: "success"}
    :ok = StateKeeper.update(%Column{card: card, column: "Review"})
    :ok = StateKeeper.update(pull_request)

    assert CardState.facts(Repo.get!(CardState, card)) == %{
             column: "Review",
             pull_request: pull_request
           }
  end

  # conductor#84: the Card's text survives a restart. Its approval lives on the Card, in Conductor's marker comments,
  # and not in the row (conductor#543).
  test "the Card's text and the files of its pull request are saved in the Card's row, and its approval is not",
       %{
         card: card
       } do
    text = %Card{card: card, body: "### Story", labels: ["Building"]}

    pull_request = %PullRequest{
      card: card,
      number: 7,
      head: "a",
      ci: "pending",
      files: ["AGENTS.md"]
    }

    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    :ok = StateKeeper.update(text)
    :ok = StateKeeper.update(pull_request)

    # The row keeps no `:spec` Fact, so the code before conductor#199 reads it after a RollBack; the read computes the
    # Fact again from the Card's text.
    refute Map.has_key?(Repo.get!(CardState, card).facts, "spec")
    refute Map.has_key?(Repo.get!(CardState, card).facts, "approved")

    assert CardState.facts(Repo.get!(CardState, card)) == %{
             column: "Build",
             card: text,
             spec: CardSpec.problems(text.body),
             pull_request: pull_request
           }
  end

  # conductor#165: the GitHost Sensor reads the code review again on each pass, and the code before it, after a
  # RollBack, reads no row that holds it.
  test "the code review is a Fact of the Card, and its row does not save it", %{card: card} do
    review = %CodeReview{card: card, commit: "c0ffee1", round: 1, verdict: "pass"}
    :ok = StateKeeper.update(%Column{card: card, column: "Review"})
    :ok = StateKeeper.update(review)

    assert StateKeeperReads.facts(card).code_review == review
    assert Repo.get!(CardState, card).facts == %{"column" => "Review"}
  end

  # conductor#57: the row keeps the ids of the Comments inside the saved Card text, where the code before conductor#57
  # reads only the keys it knows after a RollBack. A restart then sends no notice for a Comment the Engineer heard of.
  describe "the Comments of a Card (conductor#57)" do
    test "the row saves the ids of the Comments inside the Card text, and a restart notifies only a new Comment",
         %{card: card} do
      comments = %Comments{card: card, comments: [%{id: 41, body: "Go.", on: :card}]}
      :ok = StateKeeper.update(%Column{card: card, column: "Build"})
      :ok = StateKeeper.update(%Card{card: card, body: CardText.valid()})
      :ok = StateKeeper.update(comments)

      saved = Repo.get!(CardState, card).facts
      refute Map.has_key?(saved, "comments")
      assert saved["card"]["comment_ids"] == [41]

      assert CardState.facts(Repo.get!(CardState, card)).comments.comments == [
               %{id: 41, body: nil, on: nil}
             ]

      :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
      {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

      :ok = StateKeeper.update(comments)
      assert notices(card) == []

      new = %{id: 42, body: "Rename it.", on: :pull_request}
      :ok = StateKeeper.update(%{comments | comments: comments.comments ++ [new]})
      assert notices(card) == ["#{card}:input:comment:42"]
    end

    test "a row saved before conductor#57 has no Comments, so the next read of them is the state at the start" do
      saved = %CardState{card: "c#1", facts: %{"card" => %{"body" => "", "labels" => []}}}
      refute Map.has_key?(CardState.facts(saved), :comments)
    end

    # The fingerprint of each notice that ObanUniqueJob keeps for `card`.
    defp notices(card) do
      import Ecto.Query, only: [from: 2]

      for %{"card" => ^card, "command" => "notify_engineer", "fingerprint" => fingerprint} <-
            Repo.all(from(job in Oban.Job, order_by: job.id, select: job.args)),
          do: fingerprint
    end
  end

  # conductor#122: the row keeps the open blockers inside the saved Card text, so a restart keeps a blocked Card in
  # Draft before the next read.
  test "the row saves the open blockers inside the Card text, and reads them back", %{card: card} do
    blocker = %{
      card: "conductor#212",
      title: "The report",
      column: "Draft",
      since: "2026-11-28T09:00:00Z"
    }

    :ok = StateKeeper.update(%Column{card: card, column: "Build"})
    :ok = StateKeeper.update(%Card{card: card, body: CardText.valid()})
    :ok = StateKeeper.update(%Blockers{card: card, open: [blocker]})

    saved = Repo.get!(CardState, card).facts
    refute Map.has_key?(saved, "blockers")
    assert CardState.facts(Repo.get!(CardState, card)).blockers == [blocker]
  end

  describe "the required checks in the row (conductor#408)" do
    @open %PullRequest{card: "c#1", number: 7, head: "a", ci: "success", ci_commit: "a"}

    test "the row saves the required checks inside the Card text, and reads them back", %{
      card: card
    } do
      checks = %RequiredChecks{card: card, commit: "a", required: ["ci"], reported: ["ci"]}

      :ok = StateKeeper.update(%Column{card: card, column: "Build"})
      :ok = StateKeeper.update(%Card{card: card, body: CardText.valid()})
      :ok = StateKeeper.update(checks)

      saved = Repo.get!(CardState, card).facts
      refute Map.has_key?(saved, "required_checks")
      assert CardState.facts(Repo.get!(CardState, card)).required_checks == checks
    end

    # The first start after the Deploy of conductor#408 reads rows with no such key. Scenario 2 of the Card: the Check
    # fails closed for them, so the walk names no merge until the GitHost Sensor reads the required checks again.
    test "a row saved before conductor#408 reads no required checks, and its walk names no merge" do
      text = %Card{card: "c#1", body: CardText.valid(), labels: ["Building"]}
      facts = %{column: "Review", card: text, pull_request: @open}

      old = stored(CardState.new("c#1", facts))
      refute Map.has_key?(old.facts["card"], "required_checks")

      # The StateKeeper's start approves the Card from its saved column and text, as CardTable does (conductor#560,
      # conductor#543).
      read = old |> CardState.facts() |> Approval.approve()
      refute Map.has_key?(read, :required_checks)
      assert RequiredChecksReported.check(read) == :wait

      {walk, _results} = Lifecycle.walk("c#1", read, %{})
      assert %{stage: :build, fix: nil, check: RequiredChecksReported} = walk
    end

    # The row as the table gives it back: its Facts as JSON.
    defp stored(row), do: %{row | facts: row.facts |> Jason.encode!() |> Jason.decode!()}
  end

  test "a row saved before conductor#84 reads a pull request with no files" do
    saved = %CardState{
      card: "c#1",
      facts: %{
        "pull_request" => %{"number" => 7, "head" => "a", "ci" => "success", "merged" => false}
      }
    }

    assert CardState.facts(saved).pull_request.files == []
  end

  test "a call for the time before the first Clock Fact fails the caller, and the StateKeeper keeps running (conductor#203)" do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, keeper} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    assert_raise RuntimeError, ~r/no Clock Fact yet/, fn -> StateKeeper.now() end
    assert Process.whereis(StateKeeper) == keeper
  end

  test "a Card that reaches Done loses its row", %{card: card} do
    # The Board Sensor sends the Card's text before its column, so the Owner's move approves the Card (conductor#560).
    :ok = StateKeeper.update(%Card{card: card})
    :ok = StateKeeper.update(%Column{card: card, column: "Review"})
    assert Repo.get(CardState, card)

    :ok =
      StateKeeper.update(%PullRequest{
        card: card,
        number: 7,
        head: "c0ffee1",
        ci: "success",
        merged: true
      })

    assert StateKeeperReads.stage(card) == :done
    refute Repo.get(CardState, card)
  end

  # conductor#171: a saved Card whose Stage is later than its column, as a merge read by an older release leaves it,
  # publishes its CardChanged at its first Fact after a start, though its Facts and its walk do not change.
  describe "the start reconcile (conductor#171)" do
    setup %{card: card} do
      :ok = StateKeeperReads.subscribe_to_events()
      :ok
    end

    defp restart do
      :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
      {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
      :ok
    end

    test "One: a saved merged Card in Build publishes its CardChanged at its first Fact, once", %{
      card: card
    } do
      merged = %PullRequest{card: card, number: 7, head: "c1", ci: nil, merged: true}

      Repo.insert!(
        CardState.new(card, %{column: "Build", card: %Card{card: card}, pull_request: merged})
      )

      restart()
      refute_received {:event, _event}

      :ok = StateKeeper.update(%Column{card: card, column: "Build"})
      assert_received {:event, %CardChanged{card: ^card, stage: :done, column: "Build"}}

      # The next Fact of the same walk publishes no second CardChanged.
      :ok = StateKeeper.update(%Column{card: card, column: "Build"})
      refute_received {:event, %CardChanged{}}
    end

    test "Zero: a saved Card whose Stage is its column publishes nothing at its first Fact", %{
      card: card
    } do
      Repo.insert!(CardState.new(card, %{column: "Build"}))
      restart()

      :ok = StateKeeper.update(%Column{card: card, column: "Build"})
      refute_received {:event, %CardChanged{}}
    end

    # conductor#630: the row saves no code review, and the review is a Check of BuildToReview. Until the GitHost Sensor
    # reads the review again, the Card keeps the Stage of its column, and no Event moves it (the rule of conductor#40).
    test "a saved Card in Review keeps its Stage until the GitHost Sensor reads its review again",
         %{
           card: card
         } do
      green = save_green(card, "Review")
      restart()

      assert StateKeeperReads.stage(card) == :review

      # The GitHost Sensor reads the text first: the review is still unread, so nothing moves.
      :ok = StateKeeper.update(%Card{card: card, body: CardText.valid(), labels: ["Building"]})
      refute_received {:event, %CardChanged{}}
      assert StateKeeperReads.stage(card) == :review

      # Then the review: the pull request is still unread, so the walk still names no fix and publishes nothing.
      :ok = StateKeeper.update(%CodeReview{card: card, commit: "c1", round: 1, verdict: "pass"})
      refute_received {:event, %CardChanged{}}
      assert %{stage: :review, fix: nil} = StateKeeperReads.walk(card)

      # Then the pull request: the walk goes on to the merge, in Review.
      :ok = StateKeeper.update(green)
      assert StateKeeperReads.stage(card) == :review
      refute Map.has_key?(Repo.get!(CardState, card).facts, "review_unread")
    end

    # The pull request read ends the mark: the GitHost Sensor reads the review before it, so a Card with no review gets
    # its review now, in Build.
    test "the pull request read ends the mark of a Card with no review, which then waits for its review in Build",
         %{
           card: card
         } do
      green = save_green(card, "Build")
      restart()

      assert %{stage: :build, fix: nil} = StateKeeperReads.walk(card)
      :ok = StateKeeper.update(green)
      assert %{stage: :build, fix: :review_code} = StateKeeperReads.walk(card)
    end

    # Saves the row of `card` in `column`, with a valid text, a green pull request at c1 and its required checks, as the
    # StateKeeper saves a Card that passed each Check before the code review. Gives the pull request.
    defp save_green(card, column) do
      green = %PullRequest{card: card, number: 7, head: "c1", ci: "success", ci_commit: "c1"}
      checks = %RequiredChecks{card: card, commit: "c1", required: ["ci"], reported: ["ci"]}
      text = %Card{card: card, body: CardText.valid(), labels: ["Building"]}

      Repo.insert!(
        CardState.new(card, %{
          column: column,
          card: text,
          pull_request: green,
          required_checks: checks
        })
      )

      green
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

    test "a Card off the Board keeps its row with no column, so a restart ends its work again", %{
      card: card
    } do
      :ok = StateKeeper.update(engineers([card]))
      :ok = StateKeeper.update(%Column{card: card, column: nil})
      assert_received {:event, %WorkEnded{card: ^card, why: :off_board, engineer?: true}}
      assert %{facts: %{"column" => nil}} = Repo.get(CardState, card)
      refute card in StateKeeper.cards_in(["Build", "Review"])

      :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
      {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)
      :ok = StateKeeper.update(engineers([card]))
      assert_received {:event, %WorkEnded{card: ^card, why: :off_board, engineer?: true}}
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
          ci_commit: "a"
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
                ci_commit: "b"
              })

      assert_received {:event, %{card: ^card, failed_commits: ["a", "b"]}}
      refute_received {:event, %{card: ^card}}
    end

    test "the failed commits are saved in the Card's row; a Card with none has no such Fact", %{
      card: card
    } do
      pull_request = %PullRequest{card: card, number: 7, head: "a", ci: "failure"}
      :ok = StateKeeper.update(%Column{card: card, column: "Build"})
      refute Map.has_key?(StateKeeperReads.facts(card), :failed_commits)

      :ok = StateKeeper.update(pull_request)

      assert CardState.facts(Repo.get!(CardState, card)) == %{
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

    test "the saved Card keeps its label ids, and a row saved before conductor#126 has none", %{
      card: card
    } do
      fact = %Card{card: card, labels: ["type/feature"], label_ids: %{"type/feature" => [7]}}
      :ok = StateKeeper.update(fact)
      assert CardState.facts(Repo.get!(CardState, card)).card == fact

      old = %CardState{card: "c#1", facts: %{"card" => %{"body" => "", "labels" => ["x"]}}}
      assert CardState.facts(old).card.label_ids == %{}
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
      assert CardState.facts(Repo.get!(CardState, card)).column == "Build"
      assert [%{command: "move_card", result: "done"}] = elem(StateKeeper.actions_of(card), 1)

      assert log(card, "move_into_build", "done") == :ok
      assert StateKeeper.column(card) == "Build"
    end

    test "a put in Draft that is done gives a Card on no column the column Draft", %{card: card} do
      assert StateKeeper.column(card) == nil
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
