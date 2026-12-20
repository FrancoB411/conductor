defmodule Conductor.Features.Conductor134Test do
  # dendral/conductor#134: card 40's scenario "The new copy knows every Card at once" passes on every run. It flaked
  # only in the full test suite: an Engineer's shell inherits BOARD_POLLER_ENABLED=true from the running Conductor, so
  # the app of `mix test` started the board Poller, and a Poller pass that came during the hand-over changed the Facts
  # of the scenario's Card. The StateKeeper of Green then gave a wrong Stage.
  #
  # "The full test suite" is the app of `mix test` started from that shell: the Given loads its config, as
  # Conductor.Application does, and starts the Pollers that config gives. The suite runs for minutes, so a 10 s tick
  # comes inside a scenario; here a tick comes every 5 ms, so a pass can come during each of the 50 runs. A run is the
  # hand-over of the scenario: a Card in Review, then Blue's StateKeeper stops, and Green's starts with no Card and
  # reads the Card at its first reconcile (conductor#545).
  # The seed of a run picks the pause before the hand-over, so the Poller passes come at a different point each run.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: StartCommand.config/2 sets process-wide env vars, and the runs restart the StateKeeper.
  use Cabbage.Feature, async: false, file: "conductor-134.feature"

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Inputs.PollerPass
  alias Conductor.Runtime.Poller
  alias Conductor.Runtime.StateKeeper
  alias Conductor.StartCommand
  alias Conductor.StateKeeperReads

  @runs 50
  @shell %{"BOARD_POLLER_ENABLED" => "true"}

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, _board} = BoardActions.start_board()
    :ok
  end

  # Scenario: The scenario runs many times

  defgiven ~r/^the full test suite\z/, _, _state do
    config = StartCommand.config(@shell, :test)[Poller]

    # Each Poller of that config, with a name of its own: the app of this run may hold the name of a Poller.
    for %{start: {Periodic, :start_link, [opts]}} = poller <- PollerPass.children(config) do
      opts = Keyword.merge(opts, every: 5, name: Module.concat(__MODULE__, opts[:name]))
      start_supervised!(%{poller | start: {Periodic, :start_link, [opts]}})
    end

    :ok
  end

  defwhen ~r/^it runs 50 times with random seeds\z/, _, _state do
    # A run whose Green StateKeeper does not start ends the runs: the app has no StateKeeper for the next one.
    on_exit(fn -> Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper) end)

    stages =
      Enum.reduce_while(1..@runs, [], fn _run, stages ->
        seed = :rand.uniform(1_000_000)
        :rand.seed(:exsss, {seed, seed, seed})

        case hand_over() do
          {:error, _reason} = error -> {:halt, [{seed, error} | stages]}
          stage -> {:cont, [{seed, stage} | stages]}
        end
      end)

    {:ok, %{stages: Enum.reverse(stages)}}
  end

  defthen ~r/^the scenario "The new copy knows every Card at once" passes each time\z/, _, %{
    stages: stages
  } do
    assert Enum.reject(stages, fn {_seed, stage} -> stage == :review end) == []
    assert length(stages) == @runs
  end

  # One run of the hand-over: the Stage that Green's StateKeeper gives the Card, or the error of its start.
  defp hand_over do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    Fake.move(card, "Review")
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)
    :ok = BoardActions.reconcile()

    # The pause that the seed picks: the Poller passes come at a different point of each hand-over.
    Process.sleep(:rand.uniform(10))

    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)

    with {:ok, _pid} <- Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper),
         :ok <- BoardActions.reconcile(),
         do: StateKeeperReads.stage(card)
  end
end
