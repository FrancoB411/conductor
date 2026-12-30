defmodule Conductor.Features.Conductor587Test do
  # dendral/conductor#587: each module reads the Board columns from the one column list of the CommandPicker
  # (`CommandPicker.columns/2`), instead of its own hand-written list. Each scenario puts one Card in each column of the
  # Board on the test GitHost (test/support/adapters/git_host/fake.ex), and reads which columns each reader acts on.
  # The DependencyReader reads the same Cards on the Gitea twin.
  # Scenario 3 runs the Poller pass on the test GitHost and the test Engineer (test/support/fake_ai_session.ex).
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes.
  use Cabbage.Feature, async: false, file: "conductor-587.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Facts.Clock
  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.Engineers
  alias Conductor.Inputs.API.Authenticator.Account
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.Sensors.GitHost.DependencyReader
  alias Conductor.Runtime.CommandJobs
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Scope
  alias Conductor.StateKeeperReads
  alias Conductor.Tokens

  @now ~U[2026-12-20 17:00:00Z]

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    BoardActions.start_board()
  end

  # Scenario: The live columns come from the one list
  # Scenario: The Board columns of the dependency tray come from the one list

  defgiven ~r/^the CommandPicker's column list\z/, _, _context do
    board = CommandPicker.columns(:draft, :done)
    assert board == ["Draft", "Build", "Review", "Done"]
    {:ok, %{board: board, cards: one_card_in_each(board)}}
  end

  defwhen ~r/^the Board Sensor, the Authenticator and the Progress page read the columns where an Engineer works\z/,
          _,
          %{cards: cards} do
    # The Board Sensor: it gives the StateKeeper the Column Fact of each Card of the columns it reads, and of no other.
    :ok = Board.read_all()

    board_sensor =
      for {column, card} <- cards, Map.get(StateKeeperReads.facts(card), :column), do: column

    # The Authenticator: an Engineer token holds while its Card is in a column where an Engineer works.
    for {_column, card} <- cards, do: :ok = BoardActions.read_column(card)
    names = [owner: "the-owner", conductor: "conductor"]

    authenticator =
      for {column, card} <- cards,
          match?(
            {:ok, _scope},
            Account.scope(Scope.engineer_name(card), Tokens.engineer(card), names)
          ),
          do: column

    # The Progress page: the lane of each Card whose Engineer runs, in a column where an Engineer works.
    engineers = for {_column, card} <- cards, do: %Engineer{card: card, session: "s-587-#{card}"}
    :ok = StateKeeper.update(%Engineers{engineers: engineers})
    :ok = StateKeeper.update_time(%Clock{now: @now})
    {:ok, %{lanes: lanes}} = StateKeeper.lanes()
    shown = MapSet.new(lanes, & &1.card)
    progress = for {column, card} <- cards, MapSet.member?(shown, card), do: column

    {:ok,
     %{read: %{board_sensor: board_sensor, authenticator: authenticator, progress: progress}}}
  end

  defthen ~r/^each gets Build and Review, in that order\z/, _, %{read: read} do
    assert CommandPicker.columns(:build, :review) == ["Build", "Review"]
    for {reader, columns} <- read, do: assert({reader, columns} == {reader, ["Build", "Review"]})
    :ok
  end

  defwhen ~r/^the DependencyReader reads the open Cards of the Board\z/, _, %{cards: cards} do
    # The reader asks which Cards changed, which only the Gitea twin answers (conductor#797): it holds the same Cards.
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    for {column, card} <- cards, do: card |> Twin.put_card() |> Twin.move(column)
    Twin.add_milestone("conductor", "Release 2")

    # The test config names no roadmap milestone: the DependencyReader reads one, as the GitHost Sensor test does.
    saved = Application.get_env(:conductor, :roadmap)
    on_exit(fn -> Application.put_env(:conductor, :roadmap, saved) end)

    Application.put_env(:conductor, :roadmap,
      repo: "conductor",
      milestone: "Release 2",
      branch: "roadmap-graph",
      path: "ROADMAP-GRAPH.md"
    )

    %{board: read} = DependencyReader.read(nil)
    {:ok, %{tray: for({column, card} <- cards, Map.has_key?(read, card), do: column)}}
  end

  defthen ~r/^it reads Draft, Build and Review\z/, _, %{tray: tray} do
    assert CommandPicker.columns(:draft, :review) == ["Draft", "Build", "Review"]
    assert tray == ["Draft", "Build", "Review"]
    :ok
  end

  # Scenario: A move to the next column names its Transition

  defgiven ~r/^a Card that Conductor moves from Build to Review\z/, _, %{card: card} do
    # The StateKeeper writes the Action log from its first Clock Fact on.
    :ok = StateKeeper.update_time(%Clock{now: @now})
    drag_into_build(card)
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)
    {:ok, %{card: card}}
  end

  defwhen ~r/^the EventBus writes the Reason of the move\z/, _, %{card: card} do
    :ok = Board.read_all()
    reconcile()

    # The code review of the green commit ran in Build, and this read finds its Pass (conductor#630). It cancels the
    # merge, so the Card stays in Review (conductor#652).
    reconcile_holding_merge(card)
    assert Fake.moves(card) == ["Build", "Review"]
    {:ok, actions} = StateKeeper.actions_of(card)
    assert [move] = Enum.filter(actions, &(&1.command == "move_card"))
    {:ok, %{reason: move.reason}}
  end

  defthen ~r/^the Reason says "each Check of BuildToReview passed"\z/, _, %{reason: reason} do
    assert reason =~ "each Check of BuildToReview passed"
    :ok
  end

  # One new Card in each column of `board`, the lowest number first, so the lanes keep the order of `board`.
  defp one_card_in_each(board) do
    first = System.unique_integer([:positive]) * 10

    for {column, n} <- Enum.with_index(board, first) do
      card = "conductor##{n}"
      :ok = Fake.add(card, column)
      {column, card}
    end
  end

  # The board reconcile, with each merge of `card` cancelled before ObanUniqueJob runs it: the Card stays in Review
  # with no merge (conductor#652).
  defp reconcile_holding_merge(card) do
    :ok = Board.read_all()
    :ok = CommandJobs.cancel(card, "merge_pull_request")
    Oban.drain_queue(queue: :default)
    :ok
  end
end
