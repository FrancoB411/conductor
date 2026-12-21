defmodule Conductor.Features.Conductor309Test do
  # dendral/conductor#309: a Command runs at most 3 times, then stops with a Delay. ObanUniqueJob gives each job 3 tries
  # within 30 minutes; Oban then discards the job, its `conductor-error` Stop stays open with a text that says Oban runs
  # it no more, and the Stop becomes a Delay at the end of its Time budget. A newer job of the same Command that
  # completes ends the Stop.
  #
  # The steps drive the real code review (`Conductor.Commands.ReviewCode`) through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex), as conductor_284_test.exs does: the test Reviewer gives an error for
  # each try. Oban runs each try, and the Poller passes at fixed times open the Stop and make it a Delay.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-309.feature"

  import Ecto.Query, only: [from: 2]
  import ExUnit.CaptureLog

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Test.CardText

  # The time budget of conductor-error is 30 minutes.
  @past_budget 30 * 60 + 10

  @error {:error, {:claude, 1, "Prompt is too long"}}

  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,3 @@
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    start_supervised!(FakeReviewer)
    :ok
  end

  # Scenario: The third failure stops the Command

  defgiven ~r/^a Command of a Card failed 2 times\z/, _, _ do
    card = failing_card(2)
    assert review_jobs(card) == [%{state: "retryable", attempt: 2}]
    {:ok, %{card: card}}
  end

  defwhen ~r/^the Command fails a third time\z/, _, %{card: card} do
    FakeReviewer.answer(card, @error)
    retry()
    assert length(FakeReviewer.calls(card)) == 3
    :ok
  end

  defthen ~r/^Oban runs the Command no more\z/, _, %{card: card} do
    assert review_jobs(card) == [%{state: "discarded", attempt: 3}]

    # No later drain runs it: the job waits for no try.
    retry()
    assert length(FakeReviewer.calls(card)) == 3
    assert review_jobs(card) == [%{state: "discarded", attempt: 3}]
  end

  # Scenario: A stopped Command keeps its Stop

  defgiven ~r/^a Command of a Card failed 3 times\z/, _, _ do
    card = failing_card(3)
    assert review_jobs(card) == [%{state: "discarded", attempt: 3}]
    {:ok, %{card: card}}
  end

  defwhen ~r/^the Clock ticks\z/, _, _ do
    capture_log(fn -> pass(now()) end)
    :ok
  end

  defthen ~r/^the Card has an open conductor-error Stop that says Oban runs the Command no more\z/,
          _,
          %{card: card} do
    assert [%Stop{cause: "conductor-error", ended_at: nil, text: text}] = stops(card)
    assert text =~ "`review_code`"
    assert text =~ "3 tries"
    assert text =~ "Oban runs it no more"
    assert text =~ "Prompt is too long"
  end

  # Scenario: The stopped Command becomes a Delay

  defgiven ~r/^a Card has a conductor-error Stop for a Command that failed 3 times\z/, _, _ do
    card = failing_card(3)
    t0 = now()
    capture_log(fn -> pass(t0) end)
    assert [%Stop{cause: "conductor-error", delayed_at: nil}] = stops(card)
    {:ok, %{card: card, t0: t0}}
  end

  defwhen ~r/^the Stop passes its Time budget\z/, _, %{t0: t0} do
    Flow.with_flow(fn -> capture_log(fn -> pass(DateTime.add(t0, @past_budget)) end) end)
    :ok
  end

  # Since conductor#182 a Delay writes no label and no comment on the Card. Since conductor#650 the TechLead ends a
  # conductor-error Stop, so its Delay stays on the TechLead's to-do list, with the text of the Stop, and no Delay email
  # goes to the Owner.
  defthen ~r/^the TechLead's to-do list holds the Delay with the Command and its last error, and no Delay email goes to the Owner\z/,
          _,
          %{card: card} do
    assert [%Stop{cause: "conductor-error", delayed_at: %DateTime{}}] = stops(card)
    refute "Delay" in Twin.labels(card)
    refute Enum.any?(Flow.alerts(card), &(&1 =~ "`conductor-error`"))
    {:ok, items} = StateKeeper.to_do(:tech_lead)

    assert [%{cause: "conductor-error", ender: "tech-lead", delayed_at: %DateTime{}, text: text}] =
             Enum.filter(items, &(&1.card == card))

    assert text =~ "`review_code`"
    assert text =~ "3 tries"
    assert text =~ "Oban runs it no more"
    assert text =~ "Prompt is too long"
  end

  # Scenario: A newer run of the Command ends the Stop

  defwhen ~r/^a newer job of the same Command of the Card completes\z/, _, %{card: card} do
    t0 = now()
    capture_log(fn -> pass(t0) end)
    assert [%Stop{cause: "conductor-error", ended_at: nil}] = stops(card)

    # The Engineer pushes a newer commit: its code review passes (the test Reviewer passes with no saved answer).
    Twin.push(card, "c0ffee2", @diff)
    Twin.ci(card, "success")
    tick(card)
    assert length(FakeReviewer.calls(card)) == 4
    assert %{state: "completed"} = List.last(review_jobs(card))

    capture_log(fn -> pass(DateTime.add(t0, 60)) end)
    :ok
  end

  defthen ~r/^the conductor-error Stop of the Card ends\z/, _, %{card: card} do
    refute Enum.any?(stops(card), &(&1.cause == "conductor-error" and is_nil(&1.ended_at)))
  end

  # A Card in Build with a pull request whose code review failed `tries` times.
  defp failing_card(tries) do
    card = Twin.add_card("stops-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")

    FakeReviewer.answer(card, @error)
    tick(card)

    for _try <- 2..tries//1 do
      FakeReviewer.answer(card, @error)
      retry()
    end

    assert length(FakeReviewer.calls(card)) == tries
    card
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end

  # Oban runs each job that waits for its next try, once.
  defp retry, do: Oban.drain_queue(queue: :default, with_scheduled: true)

  # One Poller pass at `now`, then each Command it picked.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp now, do: DateTime.truncate(DateTime.utc_now(), :second)

  # The code review jobs of `card`, the oldest first.
  defp review_jobs(card) do
    Repo.all(
      from(job in Oban.Job,
        where: job.worker == ^inspect(ObanUniqueJob),
        where: fragment("json_extract(?, '$.card')", job.args) == ^card,
        where: fragment("json_extract(?, '$.command')", job.args) == "review_code",
        order_by: job.id,
        select: %{state: job.state, attempt: job.attempt}
      )
    )
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
