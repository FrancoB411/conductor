defmodule Conductor.Features.Conductor525Test do
  # dendral/conductor#525: one place holds each rule about Commands, columns and the Build order. Each Command module
  # declares whether it moves a Card, and StopTable reads that declaration; Events marks a saved Card as behind by the
  # CommandPicker's column order; and only the newest BuildOrder Fact sets the Build order.
  # Scenario 1 reads the Command files as Conductor reads them when it compiles (`Conductor.CommandFiles`), and queues
  # one job of each Command that moves a Card. Scenario 2 restarts the StateKeeper on a saved Card. Scenario 3 drives
  # the test GitHost (test/support/adapters/git_host/fake.ex), and reads one Card as the Gitea webhook does.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the StateKeeper, the test GitHost and the test Engineer are named processes, and scenario 2 restarts the
  # StateKeeper.
  use Cabbage.Feature, async: false, file: "conductor-525.feature"

  import Conductor.BoardActions, only: [drag_into_build: 1, reconcile: 0]
  import Conductor.Test.APIRequests, only: [save_settings: 2]
  import Phoenix.ConnTest

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.CommandFiles.Source
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Facts.Card
  alias Conductor.Core.Facts.CodeReview
  alias Conductor.Core.Facts.Column
  alias Conductor.Core.Facts.PullRequest
  alias Conductor.Core.Facts.RequiredChecks
  alias Conductor.Inputs.Sensors.Board
  alias Conductor.Runtime.CommandModules
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.StateKeeper
  alias Conductor.Runtime.StateKeeper.StopTable
  alias Conductor.Runtime.Storage.CardState
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Test.CardText

  @endpoint ConductorWeb.Endpoint

  @commands Path.expand("../../lib/conductor/commands/*.ex", __DIR__)
  @command_modules Path.expand("../../lib/conductor/runtime/command_modules.ex", __DIR__)
  @stop_table Path.expand("../../lib/conductor/runtime/state_keeper/stop_table.ex", __DIR__)

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    {:ok, board} = BoardActions.start_board()
    Phoenix.PubSub.subscribe(Conductor.PubSub, "events")
    Map.put(board, :conn, build_conn())
  end

  # Scenario: A new Command that moves a Card

  defgiven ~r/^an Engineer adds a Command module that declares that it moves a Card\z/,
           _,
           _context do
    # Each Command file that declares `moves_card: true` stands for the new one: each was once new, and declares it in
    # its own file alone.
    commands = @commands |> Path.wildcard() |> Enum.sort() |> Source.commands!()
    moving = for command <- commands, command.opts[:moves_card], do: Atom.to_string(command.name)
    still = for command <- commands, !command.opts[:moves_card], do: Atom.to_string(command.name)
    assert length(moving) == 12
    {:ok, %{moving: moving, still: still}}
  end

  defwhen ~r/^Conductor compiles\z/, _, %{moving: moving} do
    # CommandModules reads the Command files when it compiles, and compiles again when a file of the folder comes.
    # StopTable reads the Commands that move a Card from it (`CommandModules.moves_card/0`).
    refute CommandModules.__mix_recompile__?()
    assert Enum.sort(CommandModules.moves_card()) == Enum.sort(moving)
    :ok
  end

  defthen ~r/^StopTable counts each queued job of that Command as a Command in flight\z/,
          _,
          %{moving: moving, still: still} do
    jobs = for command <- moving ++ still, into: %{}, do: {command, queue(command)}
    {:ok, acting} = StopTable.acting()

    for command <- moving do
      card = jobs[command]
      assert %{command: ^command} = acting[card], "#{command} is a Command in flight"
      assert StopTable.acting_run?(command, %{})
    end

    for command <- still do
      refute Map.has_key?(acting, jobs[command]), "#{command} moves no Card"
      refute StopTable.acting_run?(command, %{})
    end

    {:ok, %{moving: moving}}
  end

  defthen ~r/^the Engineer edited no other file\z/, _, %{moving: moving} do
    # Neither StopTable nor CommandModules, which reads the Command files for it, names a Command.
    for file <- [@stop_table, @command_modules], command <- moving do
      refute File.read!(file) =~ ~r/\b#{command}\b/, "#{Path.basename(file)} names #{command}"
    end

    :ok
  end

  # Scenario: A saved Card behind its column

  defgiven ~r/^a saved Card whose Stage is Review and whose column is Build\z/, _, %{card: card} do
    # A green pull request whose code review passed: its walk stops in Review once the GitHost Sensor reads the review
    # again, while the Board holds it in Build (conductor#630: the row saves no review). Its text passes SpecValid,
    # the Owner's move into Build approved it, and the repo requires no check, as in conductor#79.
    green = %PullRequest{
      card: card,
      number: 1,
      head: "c0ffee1",
      ci: "success",
      ci_commit: "c0ffee1"
    }

    text = %Card{card: card, body: CardText.valid()}

    facts = %{
      column: "Build",
      card: text,
      approved: text,
      spec: [],
      pull_request: green,
      required_checks: %RequiredChecks{card: card, commit: "c0ffee1"}
    }

    Repo.insert!(CardState.new(card, facts))
    Fake.move(card, "Build")
    {:ok, %{facts: facts}}
  end

  defwhen ~r/^the StateKeeper starts\z/, _, %{card: card, facts: facts} do
    :ok = Supervisor.terminate_child(Conductor.WorkSupervisor, StateKeeper)
    {:ok, _pid} = Supervisor.restart_child(Conductor.WorkSupervisor, StateKeeper)

    # The first Fact of the saved Card after the start: a saved Card that is not behind publishes nothing here.
    :ok = StateKeeper.update(%Column{card: card, column: "Build"})

    # The row saves no code review, so the walk holds the Card in its column until the GitHost Sensor reads the Card
    # again (conductor#630). That read sends the review and then the pull request, and gives the Stage Review.
    :ok =
      StateKeeper.update(%CodeReview{card: card, commit: "c0ffee1", round: 1, verdict: "pass"})

    :ok = StateKeeper.update(facts.pull_request)

    :ok
  end

  defthen ~r/^Events marks the Card as behind, by the order of the CommandPicker\z/,
          _,
          %{card: card, facts: facts} do
    assert_received {:event, %CardChanged{card: ^card, stage: :review, column: "Build"} = event}

    assert Events.behind?(facts, %{stage: :review})
    assert CommandPicker.later?(:review, "Build")

    assert Enum.any?(
             CommandPicker.pick(event),
             &match?(%{command: :move_card, column: "Review"}, &1)
           )

    :ok
  end

  # Scenario: A Card that a webhook reads into Build

  defgiven ~r/^the newest BuildOrder Fact names Cards A and B\z/, _, %{conn: conn, card: running} do
    # One Engineer runs at the limit 1, so A and B wait in the Build queue.
    save_settings(conn, %{"max_running_cards" => 1})
    drag_into_build(running)
    [a, b] = [new_card(), new_card()]
    Fake.move(a, "Build")
    Fake.move(b, "Build")
    reconcile()
    assert newest_queue().waiting == [a, b]
    {:ok, %{a: a, b: b}}
  end

  defwhen ~r/^a webhook reads Card C into Build\z/, _, _context do
    c = new_card()
    Fake.move(c, "Build")
    # The Gitea webhook reads the Card that it names (`Conductor.Inputs.API.GiteaWebhook`).
    :ok = Board.read(c)
    {:ok, %{c: c}}
  end

  defthen ~r/^the Build queue holds A and B only\z/, _, %{a: a, b: b, c: c} do
    assert StateKeeper.column(c) == "Build"
    assert newest_queue().waiting == [a, b]
    :ok
  end

  defthen ~r/^the next board reconcile puts C in the Build queue at its place on the Board\z/,
          _,
          %{card: running, a: a, b: b, c: c} do
    # The Owner drags C above B on the Board.
    Fake.set_order("Build", [running, a, c, b])
    reconcile()
    assert newest_queue().waiting == [a, c, b]
    :ok
  end

  # Queues one job of `command` for a Card of its own, as ObanUniqueJob holds it until it runs, and gives the Card.
  defp queue(command) do
    card = new_card()

    :ok =
      ObanUniqueJob.enqueue(
        %{
          command: String.to_existing_atom(command),
          card: card,
          fingerprint: "#{card}:#{command}"
        },
        "A test queues it."
      )

    card
  end

  defp new_card do
    card = "conductor##{System.unique_integer([:positive])}"
    Fake.add_card(card)
    card
  end

  # The newest Build queue that the StateKeeper published.
  defp newest_queue(newest \\ nil) do
    receive do
      {:event, %BuildQueue{} = queue} -> newest_queue(queue)
    after
      0 -> newest
    end
  end
end
