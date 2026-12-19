defmodule Conductor.Features.Conductor351Test do
  # dendral/conductor#351: the Given step of "The TechLead unlinks a stale dependency" (test/features/conductor_338_test.exs)
  # passes after any earlier test. An earlier test leaves its Card in the named StateKeeper, which outlives each test,
  # and each test org of the Gitea twin names its first Card `conductor#1`, as test/conductor/runtime/no_ci_started_test.exs
  # does. So the steps play the earlier test, then the start of the next test, then the Given step of card 338.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the steps name the Gitea module as the GitHost Adapter in the app's config, and the StateKeeper and the
  # test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-351.feature"

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.DataCase
  alias Conductor.FakeAISession
  alias Conductor.Inputs.HookPass
  alias Conductor.Inputs.Sensors
  alias Conductor.Inputs.StopsPass
  alias Conductor.Runtime.StateKeeper.Stops
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Runtime.Storage.Stop
  alias Conductor.Test.APIRequests
  alias Conductor.Test.CardText
  alias Ecto.Adapters.SQL.Sandbox

  # The fixed time of the scenario of card 338.
  @now ~U[2026-12-05 18:00:00Z]

  # The steps start and end the sandbox of each test themselves: the earlier test's sandbox ends, as at the end of
  # each test, and the next test's sandbox starts with its setup.
  setup do
    start_supervised!(FakeAISession)
    :ok
  end

  defgiven ~r/^the scenario "The TechLead unlinks a stale dependency"\z/, _, _ do
    # An earlier test: its Card `conductor#1` is in Build, its Engineer runs, and its Stop is open at a later time.
    # It starts as each test that is not async starts: with a fresh StateKeeper, so the test that ran before this one
    # leaves nothing in it. Its owner stops even when a step fails, or each later test that is not async finds the
    # sandbox still shared and fails.
    sandbox = Sandbox.start_owner!(Repo, shared: true)
    on_exit(fn -> stop_owner(sandbox) end)
    DataCase.forget_earlier_tests()
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    earlier = Twin.add_card()
    Twin.write_card(earlier, CardText.valid())
    Twin.move(earlier, "Build")
    tick(earlier)

    HookPass.send(earlier, "Stop", DateTime.add(@now, 600), %{
      "last_assistant_message" => "Pushed."
    })

    # The Board Poller reads the Card after the idle hook: before that read, the Engineer may have opened a pull
    # request, so the Card waits on no person yet (conductor#542).
    tick(earlier)
    StopsPass.run(DateTime.add(@now, 610))
    assert [%Stop{ended_at: nil}] = stops(earlier)
    :ok = Sandbox.stop_owner(sandbox)
    {:ok, %{earlier: earlier}}
  end

  defwhen ~r/^the full test suite runs with any seed\z/, _, %{earlier: earlier} do
    # The next test starts, as the setup of each test that is not async starts it, and the setup of card 338 sends its
    # Clock Fact.
    :ok = DataCase.setup_sandbox(%{async: false})
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    :ok = APIRequests.clock_fact(@now)

    # The Given step of card 338: its Card gets the name of the earlier test's Card.
    card = Twin.add_card()
    assert card == earlier
    Twin.write_card(card, CardText.valid())
    blocker = Twin.add_card()
    Twin.depend(card, blocker)
    Twin.move(card, "Build")
    tick(card)
    StopsPass.run(@now)
    Oban.drain_queue(queue: :default)
    {:ok, %{card: card}}
  end

  defthen ~r/^the scenario passes, and each of its Stops begins before it ends\z/, _, %{
    card: card
  } do
    assert [%Stop{cause: "blocked", began_at: @now, ended_at: nil}] = stops(card)

    for %Stop{began_at: began_at, ended_at: %DateTime{} = ended_at} <- stops(card) do
      assert DateTime.compare(began_at, ended_at) != :gt
    end

    :ok
  end

  # One tick of the Poller for one Card: each Sensor reads it, and ObanUniqueJob runs each Command picked.
  defp tick(card) do
    :ok = Sensors.GitHost.read(card)
    :ok = BoardActions.read_column(card)
    Oban.drain_queue(queue: :default)
  end

  # The Given step stops its owner when it passes; this stop then finds no owner.
  defp stop_owner(sandbox) do
    Sandbox.stop_owner(sandbox)
  catch
    :exit, _reason -> :ok
  end

  defp stops(card) do
    {:ok, stops} = Stops.of_card(card)
    stops
  end
end
