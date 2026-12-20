defmodule Conductor.BoardActions do
  @moduledoc """
  The Owner's actions on the board of the test GitHost (test/support/adapters/git_host/fake.ex), for the feature tests. An
  action moves a Card, then runs the board reconcile and each Command it picks, with the Engineer that config names.
  No action depends on the AI tool of the Engineer.
  """

  # Its own top-level boundary: only the feature tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [
      {Conductor, :compile},
      Conductor.Core,
      Conductor.FakeAISession,
      Conductor.Adapters.GitHost.Fake,
      Conductor.Inputs,
      Conductor.Runtime
    ],
    exports: []

  import ExUnit.Callbacks, only: [on_exit: 1, start_supervised!: 1]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Core.Facts.BuildOrder
  alias Conductor.Core.Facts.Column
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper

  @doc """
  Starts the test GitHost and the test Engineer for a feature test, and adds a new Card in Draft. Each scenario gets
  its own Card, because the StateKeeper keeps the Cards of the earlier scenarios.
  """
  def start_board do
    start_supervised!(Fake)
    start_supervised!(FakeAISession)

    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    {:ok, %{card: card}}
  end

  @doc "Adds a new Card of its own to the test GitHost, and moves it into Build, so its Engineer runs. The Card."
  def new_card_in_build do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    drag_into_build(card)
    card
  end

  @doc "Moves `card` into Build on the test GitHost, runs the board reconcile, and runs each Command it picks."
  def drag_into_build(card) do
    Fake.move(card, "Build")
    reconcile()
  end

  @doc """
  The Owner's grant moves `card`, a Card in Draft whose Engineer ran in an earlier Build, into Build again
  (conductor#496): ObanUniqueJob keeps the move and runs it.
  """
  @spec grant_into_build(String.t()) :: :ok
  def grant_into_build(card) do
    :ok =
      ObanUniqueJob.enqueue(
        %{command: :move_into_build, card: card, fingerprint: "#{card}:grant-1"},
        "The Owner's grant: move #{card} into Build."
      )

    Oban.drain_queue(queue: :default)
    :ok
  end

  @doc "Runs the board reconcile, as one tick of the Poller does, and runs each Command it picks."
  def reconcile do
    :ok = Board.read_all()
    # ObanUniqueJob runs each Command it holds (Oban runs no queue in the tests: config/test.exs).
    Oban.drain_queue(queue: :default)
    :ok
  end

  @doc """
  Names `host` as the GitHost Adapter in the app's config until the test ends, such as the Gitea module that talks to
  the Gitea twin. A test that calls it is not async.
  """
  def use_git_host(host) do
    saved = Application.fetch_env!(:conductor, :git_host)
    Application.put_env(:conductor, :git_host, host)
    on_exit(fn -> Application.put_env(:conductor, :git_host, saved) end)
  end

  @doc """
  Reads the column of one Card from the GitHost that config names, and sends it to the StateKeeper as a `Column` Fact.
  The Board Sensor of lib/ reads the columns of the Board only (`Board.read_all/0`); the tests read one Card in any
  column. A Card in Build also gets the `BuildOrder` Fact that names it alone, as the board reconcile of a Board with
  this one Card in Build gives: only that Fact sets the Build order (conductor#525). The other Cards that the test
  GitHost holds, such as those of other tests on the Gitea twin, get no Engineer.
  """
  def read_column(card) do
    {:ok, column} = Application.fetch_env!(:conductor, :git_host).column(card)
    :ok = StateKeeper.update(%Column{card: card, column: column})
    if column == "Build", do: StateKeeper.update(%BuildOrder{order: [card]}), else: :ok
  end
end
