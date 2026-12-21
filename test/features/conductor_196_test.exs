defmodule Conductor.Features.Conductor196Test do
  # dendral/conductor#196: Oban's jobs table has a bound and a remover. The scenarios run the Poller pass (the board
  # reconcile, then the Engineers Sensor) on the test GitHost (test/support/adapters/git_host/fake.ex) and the test
  # Engineer (test/support/fake_ai_session.ex), then run the Commands it picked, as conductor_58_test.exs does.
  # The Pruner is a plugin, and Oban runs no plugin in the tests (config/test.exs), so scenario 2 runs the Pruner's own
  # delete, `Oban.Engine.prune_jobs/3`, with the `max_age` of config/config.exs.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and ObanUniqueJob writes to
  # the shared sandbox.
  use Cabbage.Feature, async: false, file: "conductor-196.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1]
  import Ecto.Query, only: [from: 2]

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.FakeAISession
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Inputs.Sensors.Engineers
  alias Conductor.Runtime.Storage.CardState
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.StateKeeperReads

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    start_supervised!(Fake)
    start_supervised!(FakeAISession)
    {:ok, %{card: new_card()}}
  end

  # Scenario: The jobs of a Done Card go with its row

  defgiven ~r/^a Card with completed jobs\z/, _, %{card: card} do
    in_review(card)
    assert Repo.get(CardState, card)
    assert "start_engineer" in commands(card, "completed")
    assert "review_code" in commands(card, "completed")
    :ok
  end

  defwhen ~r/^the Card's Walk gives Done and the StateKeeper deletes its card_states row\z/,
          _,
          %{card: card} do
    # The merge runs, and the next read finds the merged pull request.
    Oban.drain_queue(queue: :default)
    assert Fake.merges(card) == 1
    :ok = Board.read_all()
    assert StateKeeperReads.stage(card) == :done
    refute Repo.get(CardState, card)
    # The step into Done deleted the Card's jobs that ran, with its row.
    assert commands(card, "completed") == []

    # Done picks the Commands that end the Card, such as the Stop Command. The next Poller passes run them.
    assert "stop_engineer" in commands(card, "available")
    pass()
    pass()
    refute FakeAISession.running?(card)
    :ok
  end

  defthen ~r/^the jobs table holds no job of that Card\z/, _, %{card: card} do
    assert all_commands(card) == []
    :ok
  end

  # Scenario: An open Card keeps its start job

  defgiven ~r/^a Card in Build whose start_engineer job completed\z/, _, %{card: card} do
    drag_into_build(card)
    pass()
    assert FakeAISession.running?(card)
    # The move into Build also wrote the approval comment of the Card (conductor#543).
    assert commands(card, "completed") == ["report_change", "start_engineer"]
    :ok
  end

  defwhen ~r/^the remover runs\z/, _, _context do
    # The remover at Done: another Card reaches Done.
    other = new_card()
    in_review(other)
    Oban.drain_queue(queue: :default)
    :ok = Board.read_all()
    assert StateKeeperReads.stage(other) == :done
    assert commands(other, "completed") == []

    # The Pruner, at the max_age of config.
    {:ok, _pruned} = prune(max_age())
    :ok
  end

  defthen ~r/^the start_engineer job of that Card stays, and no second Engineer starts\z/,
          _,
          %{card: card} do
    assert commands(card, "completed") == ["report_change", "start_engineer"]
    pass()
    assert FakeAISession.starts() |> Enum.filter(&(&1 == card)) == [card]

    # A Card that stays open longer than max_age loses its start job to the Pruner. The CommandPicker picks the start
    # again only when the Walk changes; then ObanUniqueJob keeps it, and the Engineer runs, so the Command starts no
    # second one (ADR 0005, item 1; test/conductor/commands/start_engineer_test.exs).
    {:ok, _pruned} = prune(0)
    assert commands(card, "completed") == []
    pass()
    assert FakeAISession.starts() |> Enum.filter(&(&1 == card)) == [card]
    :ok
  end

  defp new_card do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    card
  end

  # A Card in Review whose Engineer runs, whose code review passed, and whose merge waits in ObanUniqueJob
  # (conductor_58_test.exs).
  defp in_review(card) do
    drag_into_build(card)
    Fake.open_pull_request(card, "c0ffee1")
    Fake.ci_passed(card)
    :ok = Board.read_all()
    :ok = Engineers.read_all()

    # The code review runs in Build right after the green CI, and the next read finds its Pass (conductor#630).
    Oban.drain_queue(queue: :default)
    :ok = Board.read_all()
    assert StateKeeperReads.stage(card) == :review
  end

  # One Poller pass: the board reconcile and the Engineers Sensor, then each Command it picked.
  defp pass do
    :ok = Board.read_all()
    :ok = Engineers.read_all()
    Oban.drain_queue(queue: :default)
    :ok
  end

  # The Pruner's delete: each completed, cancelled or discarded job older than `seconds`.
  defp prune(seconds),
    do: Oban.Engine.prune_jobs(Oban.config(), Oban.Job, max_age: seconds, limit: 10_000)

  defp max_age,
    do: Application.fetch_env!(:conductor, Oban)[:pruner][:max_age] |> Oban.Period.to_seconds()

  # The Commands of all jobs of `card`, in any state, sorted.
  defp all_commands(card) do
    Repo.all(
      from(job in Oban.Job,
        where: fragment("json_extract(?, '$.card')", job.args) == ^card,
        select: fragment("json_extract(?, '$.command')", job.args)
      )
    )
    |> Enum.sort()
  end

  # The Commands of the jobs of `card` in `state`, sorted.
  defp commands(card, state) do
    Repo.all(
      from(job in Oban.Job,
        where: job.state == ^state,
        where: fragment("json_extract(?, '$.card')", job.args) == ^card,
        select: fragment("json_extract(?, '$.command')", job.args)
      )
    )
    |> Enum.sort()
  end
end
