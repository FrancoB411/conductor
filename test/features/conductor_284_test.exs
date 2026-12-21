defmodule Conductor.Features.Conductor284Test do
  # dendral/conductor#284: a `conductor-error` Stop names the Command that fails, its tries and its last error, so the
  # TechLead and the Owner find the cause without a server log.
  #
  # The steps drive the real code review (`Conductor.Commands.ReviewCode`) through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex), as the tests of conductor#165 do. The test Reviewer gives the real
  # error of card 49: `{:error, {:claude, 1, out}}` from `Reviewer.ClaudeCode`, where `out` is the recorded stdout of
  # the Reviewer's `claude` call with a prompt past the model's limit (test/cassettes/claude_review_prompt_too_long.json).
  # Oban runs the job and saves its error, and the Poller passes at fixed times make the Stop a Delay.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-284.feature"

  import ExUnit.CaptureLog

  alias Conductor.Adapters.Activepieces.Flow
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.FakeReviewer
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Test.CardText

  # A secret that a failing Command could put in its error, such as a token in an environment line.
  @token "gt_7f3a9c2e81d4b6"

  # The time budget of conductor-error is 30 minutes.
  @past_budget 30 * 60 + 10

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

  defgiven ~r/^a Card whose code review Command fails with an error that holds a token\z/, _, _ do
    %{"interactions" => [%{"response" => %{"exit_code" => 1, "stdout" => out}}]} =
      "test/cassettes/claude_review_prompt_too_long.json" |> File.read!() |> Jason.decode!()

    error = {:error, {:claude, 1, String.trim(out) <> "\nGITEA_TOKEN=#{@token}"}}
    card = Twin.add_card("errors-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "success")

    # The first try fails, and Oban runs it again later.
    FakeReviewer.answer(card, error)
    tick(card)
    assert length(FakeReviewer.calls(card)) == 1
    {:ok, %{card: card, error: error}}
  end

  # The Stop opens after the first try. The second try fails while it is open, so the pass past the budget gives the
  # Stop its new text and saves the Delay at the same time: the comment quotes the newest tries.
  defwhen ~r/^the Stop becomes a Delay\z/, _, %{card: card, error: error} do
    t0 = DateTime.truncate(DateTime.utc_now(), :second)
    capture_log(fn -> pass(t0) end)
    assert [%Stop{cause: "conductor-error", delayed_at: nil, text: first}] = stops(card)
    assert first =~ "1 try,"

    FakeReviewer.answer(card, error)
    Oban.drain_queue(queue: :default, with_scheduled: true)
    assert length(FakeReviewer.calls(card)) == 2

    # The alert of the Delay reaches the Owner as one message (conductor#207); since conductor#182 Conductor writes no
    # comment on the Card.
    Flow.with_flow(fn -> capture_log(fn -> pass(DateTime.add(t0, @past_budget)) end) end)
    assert [%Stop{cause: "conductor-error", delayed_at: %DateTime{}}] = stops(card)
    :ok
  end

  # conductor#650: the TechLead ends a conductor-error Stop, so its Delay stays on the TechLead's to-do list, and no
  # Delay email of it goes to the Owner. The item holds the text of the Stop.
  defthen ~r/^the TechLead's to-do item names the Command, its tries and its last error\z/,
          _,
          %{card: card} do
    {:ok, items} = StateKeeper.to_do(:tech_lead)

    assert [%{cause: "conductor-error", ender: "tech-lead", text: text}] =
             Enum.filter(items, &(&1.card == card))

    assert delay_comments(card) == []
    refute Enum.any?(Flow.alerts(card), &(&1 =~ "`conductor-error`"))
    assert text =~ "`review_code`"
    assert text =~ "2 tries"
    assert text =~ "prompt_too_long"
    assert text =~ "Prompt is too long"
    # The Stop keeps the same text.
    assert [%Stop{text: ^text}] = stops(card)
    {:ok, %{text: text}}
  end

  defthen ~r/^the item holds no token\z/, _, %{text: text} do
    refute text =~ @token
    assert text =~ "GITEA_TOKEN=[REDACTED]"
    :ok
  end

  # The Delay comments that Conductor wrote on the Card.
  defp delay_comments(card),
    do: Enum.filter(Twin.comments(card), &(&1 =~ "Conductor saved a Delay"))

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end

  # One Poller pass at `now`, then each Command it picked.
  defp pass(now) do
    StopsPass.run(now)
    Oban.drain_queue(queue: :default)
    :ok
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
