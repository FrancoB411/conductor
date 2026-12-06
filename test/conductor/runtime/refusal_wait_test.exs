defmodule Conductor.Runtime.RefusalWaitTest do
  @moduledoc """
  conductor#222: a refusal by the AI Coding Tool's own guard of a call that the Card names is one Wait for the
  TechLead. The same refusal twice on one commit gives one Wait only, a call that no line of the Card names gives none,
  and only a prompt of the TechLead or of the Owner ends the Wait.
  """

  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import ExUnit.CaptureLog, only: [capture_log: 1]

  alias Conductor.BoardActions
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.Refusal
  alias Conductor.FakeAISession
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.CardTable
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Test.CardText

  @t0 ~U[2026-12-01 05:13:00Z]
  @line "- The Engineer installs the npm package `left-pad`."

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, %{card: card}} = BoardActions.start_board()
    drag_into_build(card)

    :ok =
      StateKeeper.update(%Card{
        card: card,
        body: CardText.valid(put: %{"Implementation Plan" => @line}),
        state: "open"
      })

    {:ok, card: card}
  end

  test "the same refusal twice on one commit records one Wait only, and a new commit records it again",
       %{
         card: card
       } do
    assert StateKeeper.refused(refusal(card, @t0)) == :recorded
    assert StateKeeper.refused(refusal(card, DateTime.add(@t0, 5))) == :repeat
    StopsPass.run(DateTime.add(@t0, 10))

    assert [%Stop{cause: "guard-refused", ended_at: nil} = wait] = stops(card)
    assert wait.began_at == @t0
    assert wait.text =~ "npm install left-pad"
    assert wait.text =~ @line

    :ok = StateKeeper.update(%PullRequest{card: card, number: 1, head: "c0ffee1", ci: "pending"})
    assert StateKeeper.refused(refusal(card, DateTime.add(@t0, 20))) == :recorded
  end

  test "a call that no line of the Card names records nothing", %{card: card} do
    refusal = %{refusal(card, @t0) | command: "rm -rf /tmp/build", description: "Clean up"}
    assert StateKeeper.refused(refusal) == :not_named
    StopsPass.run(DateTime.add(@t0, 10))
    refute Enum.any?(stops(card), &(&1.cause == "guard-refused"))

    # A Card whose text the StateKeeper does not hold names no call.
    assert StateKeeper.refused(refusal("conductor#0", @t0)) == :not_named
  end

  test "a prompt of Conductor leaves the Wait open, and the TechLead's prompt ends it for good",
       %{
         card: card
       } do
    assert StateKeeper.refused(refusal(card, @t0)) == :recorded

    # The Engineer works on after a prompt of Conductor: the refusal still waits for a person.
    prompt_line(card, DateTime.add(@t0, 10), "CI failed. <!-- from=conductor -->")
    StopsPass.run(DateTime.add(@t0, 20))
    assert [%Stop{cause: "guard-refused", ended_at: nil}] = stops(card)

    prompt_line(card, DateTime.add(@t0, 30), "Use pad-left instead. <!-- from=tech-lead -->")
    StopsPass.run(DateTime.add(@t0, 40))
    assert [%Stop{cause: "guard-refused", ended_by: "tech-lead"} = ended] = stops(card)
    assert ended.ended_at == DateTime.add(@t0, 30)

    # The answer holds when the Engineer's line moves on: no second Wait starts.
    FakeAISession.write_line(
      card,
      Jason.encode!(%{
        "at" => DateTime.to_unix(DateTime.add(@t0, 50)),
        "input" => %{"hook_event_name" => "Stop", "last_assistant_message" => "Done."}
      })
    )

    StopsPass.run(DateTime.add(@t0, 60))
    refute Enum.any?(stops(card), &(&1.cause == "guard-refused" and &1.ended_at == nil))
  end

  test "a refusal that the table cannot record answers :error, logs it, and the StateKeeper goes on",
       %{
         card: card
       } do
    Repo.query!("""
    CREATE TRIGGER refusals_busy BEFORE INSERT ON refusals
    BEGIN SELECT RAISE(ABORT, 'database is busy'); END
    """)

    log = capture_log(fn -> assert StateKeeper.refused(refusal(card, @t0)) == :error end)
    assert log =~ "The StateKeeper could not record a refusal of #{card}: database is busy"
  end

  test "a read or an answer of the table that fails records no Wait at that Clock Fact, and the next one does",
       %{
         card: card
       } do
    assert StateKeeper.refused(refusal(card, @t0)) == :recorded
    Repo.query!("ALTER TABLE refusals RENAME TO refusals_away")
    log = capture_log(fn -> StopsPass.run(DateTime.add(@t0, 10)) end)
    assert log =~ "The StateKeeper could not read the refusals"
    Repo.query!("ALTER TABLE refusals_away RENAME TO refusals")

    Repo.query!("""
    CREATE TRIGGER refusals_busy BEFORE UPDATE ON refusals
    BEGIN SELECT RAISE(ABORT, 'database is busy'); END
    """)

    prompt_line(card, DateTime.add(@t0, 20), "Go on. <!-- from=tech-lead -->")
    log = capture_log(fn -> StopsPass.run(DateTime.add(@t0, 30)) end)
    assert log =~ "The StateKeeper could not answer the refusals of #{card}"
    assert [%Stop{cause: "guard-refused", ended_at: nil}] = stops(card)
  end

  test "the step into Done deletes the refusals of the Card", %{card: card} do
    assert StateKeeper.refused(refusal(card, @t0)) == :recorded
    :ok = CardTable.delete_done(card, false)
    assert Repo.aggregate(Conductor.Runtime.Storage.Refusal, :count) == 0
  end

  defp refusal(card, at),
    do: %Refusal{
      card: card,
      tool: "Bash",
      command: "npm install left-pad",
      description: "Install left-pad",
      reason: "[Undermining Oversight]",
      at: DateTime.to_unix(at)
    }

  defp prompt_line(card, at, prompt),
    do:
      FakeAISession.write_line(
        card,
        Jason.encode!(%{
          "at" => DateTime.to_unix(at),
          "input" => %{"hook_event_name" => "UserPromptSubmit", "prompt" => prompt}
        })
      )

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
