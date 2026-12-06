defmodule Conductor.Features.Conductor274Test do
  # dendral/conductor#274: the Fresh Start of red CI gives the first prompt and then the prompt of red CI, which names
  # the newest red commit, each failed check and the address of its log. The Fresh Start waits for the end of the
  # Engineer's turn. The steps drive the real Gitea Adapter through the Gitea twin
  # (test/support/adapters/git_host/gitea/twin.ex), whose CI is one Gitea Actions job, and the test Engineer
  # (test/support/fake_ai_session.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper is a
  # named process.
  use Cabbage.Feature, async: false, file: "conductor-274.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors
  alias Conductor.Test.CardText

  @diff """
  diff --git a/lib/report.ex b/lib/report.ex
  --- a/lib/report.ex
  +++ b/lib/report.ex
  @@ -1,2 +1,3 @@
   defmodule Report do
  +  def lines(card), do: [card]
   end
  """

  # The one CI job of the twin: its name. Its log is at `/<org>/<repo>/actions/runs/1/jobs/1` on the twin (log/1).
  @check "PR QA / test (pull_request)"

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    start_supervised!(FakeAISession)
    :ok
  end

  # Scenario: A second red commit gives a Fresh Start that names the failed checks

  defgiven ~r/^a Card in Build whose pull request has one red commit\z/, _, _ do
    {:ok, %{card: one_red_commit()}}
  end

  defwhen ~r/^CI fails on a second commit\z/, _, %{card: card} do
    Twin.push(card, "c0ffee2", @diff)
    Twin.ci(card, "failure")
    tick(card)
    :ok
  end

  defthen ~r/^the Engineer's session gets the first prompt\z/, _, %{card: card} do
    assert [{^card, prompt}] = FakeAISession.fresh_start_prompts()
    assert prompt =~ "read AGENTS.md"
    {:ok, %{prompt: prompt}}
  end

  defthen ~r/^then a prompt that names the second commit, each failed check and the address of its log\z/,
          _,
          %{card: card, prompt: prompt} do
    [first, red] = String.split(prompt, "CI ended red on commit ", parts: 2)
    assert first =~ "read AGENTS.md"
    assert red =~ ~r/\Ac0ffee2 /
    assert red =~ @check
    assert red =~ "`#{@check}` (log: #{log(card)})"
    :ok
  end

  # Scenario: The Fresh Start waits for the end of the Engineer's turn

  defgiven ~r/^a Card whose Engineer is in a turn\z/, _, _ do
    card = one_red_commit()
    turn(card, "UserPromptSubmit")
    {:ok, %{card: card, before: FakeAISession.calls()}}
  end

  defthen ~r/^Conductor types nothing into the session until the Engineer ends its turn\z/,
          _,
          %{card: card, before: before} do
    # The Fresh Start waits: a later run in the turn types nothing either.
    run_waiting_commands()
    assert FakeAISession.calls() == before

    turn(card, "Stop")
    run_waiting_commands()
    assert [{^card, prompt}] = FakeAISession.fresh_start_prompts()
    assert prompt =~ "CI ended red on commit c0ffee2"
    :ok
  end

  # A Card in Build with its Engineer between turns, whose pull request has one red commit, c0ffee1, that Conductor
  # told the Engineer about.
  defp one_red_commit do
    card = Twin.add_card("red-#{System.unique_integer([:positive])}")
    Twin.write_card(card, CardText.valid())
    Twin.move(card, "Build")
    tick(card)
    turn(card, "Stop")
    Twin.open_pull_request(card, "c0ffee1", ["lib/report.ex"])
    Twin.diff(card, @diff)
    Twin.ci(card, "failure")
    tick(card)
    assert FakeAISession.prompts() == [{card, "c0ffee1"}]
    assert FakeAISession.fresh_starts() == []
    card
  end

  # The address of the log of the twin's CI job on the Card's repo, as the Engineer opens it on the Gitea of the tests.
  defp log(card) do
    config = Application.fetch_env!(:conductor, Gitea)
    [repo, _number] = String.split(card, "#")
    "#{config[:url]}/#{config[:org]}/#{repo}/actions/runs/1/jobs/1"
  end

  # The Engineer's hook `hook` writes its state line, as Claude Code's hooks do (conductor#53).
  defp turn(card, hook),
    do: FakeAISession.write_line(card, FakeAISession.state_line(hook, DateTime.utc_now(), %{}))

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = BoardActions.read_column(card)
    :ok = Sensors.GitHost.read(card)
    Oban.drain_queue(queue: :default)
  end

  # Runs each Command that waits for a later time, such as a Fresh Start that waits for the end of a turn.
  defp run_waiting_commands, do: Oban.drain_queue(queue: :default, with_scheduled: true)
end
