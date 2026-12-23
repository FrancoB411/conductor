defmodule Conductor.Features.Conductor64Test do
  @moduledoc """
  The scenarios of conductor#64. The laws job runs the three scenarios tagged `@laws`: Lean checks the proof of each
  law for every Event (`MIX_ENV=laws mix test --only laws`, in `nix develop`). The scenario "A broken law fails CI"
  carries `@law_mutants` (conductor#613). The laws job runs it with `--only law_mutants`. The default `mix test` runs
  the scenario of the Command names, on the test database.
  """

  # Not async: ObanUniqueJob writes to the shared sandbox.
  use Cabbage.Feature, async: false, file: "conductor-64.feature"
  use Mimic

  import Ecto.Query, only: [from: 2]

  alias Conductor.Core.CommandNames
  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.ChecksRan
  alias Conductor.Core.Events.DependenciesChanged
  alias Conductor.Core.Events.EpicMet
  alias Conductor.Core.Events.InputArrived
  alias Conductor.Core.Events.InputChanged
  alias Conductor.Core.Events.StopChanged
  alias Conductor.Core.Events.TechLeadMissing
  alias Conductor.Core.Events.ToDoChanged
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts.Dependencies
  alias Conductor.Laws
  alias Conductor.Runtime.ObanUniqueJob
  alias Conductor.Runtime.Storage.Repo
  alias Conductor.Scope

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    # The API reads the time from the StateKeeper (conductor#126).
    :ok = Conductor.Test.APIRequests.clock_fact()
    {:ok, card: "conductor##{System.unique_integer([:positive])}"}
  end

  defgiven ~r/^any CardChanged Event\z/, _vars, state do
    # The law holds for this Event too: before conductor#64 its text said "at most two", and this Event gave three.
    # Since conductor#203 the Build queue starts the Engineer, so it gives two.
    assert Laws.holds?(:at_most_one_command_of_each_kind, [
             state.card,
             :build,
             :start_engineer,
             "#{state.card}:start_engineer",
             "Draft",
             nil,
             ["c0ffee1", "c0ffee2"]
           ])

    {:ok, state}
  end

  # docs/laws/core.md, Law 2.2.3 (conductor#408): both callers of the EventBus pick with `pick/1`, so the law states
  # the path that production runs.
  defwhen ~r/^the CommandPicker picks its Commands\z/, _vars, state do
    {:ok, Map.put(state, :law, :merge_only_in_review_at_head)}
  end

  defwhen ~r/^the CommandPicker picks\z/, _vars, state do
    {:ok, Map.put(state, :law, :at_most_one_command_of_each_kind)}
  end

  defthen ~r/^it picks merge_pull_request if and only if the stage is review, .+ the Command names the event's head\z/,
          _vars,
          state do
    assert state.law == :merge_only_in_review_at_head

    # The law as a function, on the Event of a Card in Review whose fix is the merge, and on the same Event in Build.
    assert Laws.holds?(:merge_only_in_review_at_head, [
             state.card,
             :review,
             :merge_pull_request,
             "v1:abc",
             "Review",
             "c0ffee1",
             []
           ])

    assert Laws.holds?(:merge_only_in_review_at_head, [
             state.card,
             :build,
             :merge_pull_request,
             "v1:abc",
             "Build",
             "c0ffee1",
             []
           ])

    assert Laws.verify() == :ok
  end

  defthen ~r/^it picks at most three Commands, and no two of the same kind\z/, _vars, state do
    assert state.law == :at_most_one_command_of_each_kind
    assert Laws.verify() == :ok
  end

  defgiven ~r/^any Card and any Stage of the four\z/, _vars, state do
    {:ok, state}
  end

  defwhen ~r/^the CommandPicker picks a move_card Command\z/, _vars, state do
    [move] = CommandPicker.pick(%CardChanged{card: state.card, stage: :review, column: "Build"})
    {:ok, Map.put(state, :move, move)}
  end

  defthen ~r/^the Command carries the column of that Stage as its own value, and no module reads the column out of the fingerprint\z/,
          _vars,
          state do
    assert Laws.verify() == :ok
    assert state.move.column == "Review"
    refute function_exported?(CommandPicker, :move_column, 1)

    # ObanUniqueJob moves the Card into the column that the job carries, whatever its fingerprint says.
    expect(Conductor.Commands.MoveCard, :run, fn %Scope{}, params ->
      send(self(), {:moved, params})
      :ok
    end)

    job = %{
      "command" => "move_card",
      "card" => state.card,
      "fingerprint" => "#{state.card}:review",
      "column" => "Build"
    }

    assert ObanUniqueJob.perform(%Oban.Job{args: job}) == :ok
    assert_received {:moved, %{card: card, column: "Build"}}
    assert card == state.card
  end

  defgiven ~r/^each Command that the CommandPicker can pick\z/, _vars, %{card: card} = state do
    # The API hands the one Command that the CommandPicker never picks: write_settings, when a grant starts or
    # ends (conductor#72). Its field card holds an Account.
    # The redraw of the roadmap names the roadmap as its Card (conductor#73); here it names the test's Card, so the
    # step reads its job back with the others.
    # The code review and the search for shortcut tags run in Build since conductor#630.
    commands =
      CommandPicker.admit(%BuildQueue{waiting: [card], running: 0, limit: 1}) ++
        CommandPicker.pick(%CardChanged{
          card: card,
          stage: :build,
          fix: :start_engineer,
          fingerprint: "#{card}:start"
        }) ++
        CommandPicker.pick(%CardChanged{
          card: card,
          stage: :review,
          fix: :merge_pull_request,
          fingerprint: "abc",
          head: "abc",
          column: "Review"
        }) ++
        CommandPicker.pick(%CardChanged{
          card: card,
          stage: :build,
          fix: :tell_engineer,
          fingerprint: "v1:ci-green",
          head: "c0ffee1",
          failed_commits: ["c0ffee1"],
          column: "Build"
        }) ++
        CommandPicker.pick(%CardChanged{
          card: card,
          stage: :build,
          failed_commits: ["a", "b"],
          column: "Build"
        }) ++
        CommandPicker.pick(%CardChanged{card: card, stage: :review, column: "Build"}) ++
        CommandPicker.pick(%CardChanged{
          card: card,
          stage: :build,
          fix: :review_code,
          fingerprint: "c0ffee2",
          head: "c0ffee2",
          column: "Build"
        }) ++
        CommandPicker.pick(%CardChanged{
          card: card,
          stage: :build,
          fix: :find_shortcuts,
          fingerprint: "c0ffee2:conductor/sc-0f9566ea",
          head: "c0ffee2",
          column: "Build"
        }) ++
        CommandPicker.update(%CardChanged{
          card: card,
          stage: :build,
          fix: :update_branch,
          fingerprint: "c0ffee3",
          head: "c0ffee3",
          column: "Build"
        }) ++
        CommandPicker.post(%ChecksRan{
          card: card,
          head: "c0ffee2",
          checks: [%{"check" => "CIGreen", "result" => "fail"}],
          hash: "v1:c0ffee"
        }) ++
        CommandPicker.stop(%WorkEnded{card: card, why: :done, engineer?: true}) ++
        CommandPicker.show(stop_changed(card, :shown)) ++
        CommandPicker.show(stop_changed(card, :delayed)) ++
        CommandPicker.report(%InputChanged{
          card: card,
          key: "story:abc",
          text: "The Story changed."
        }) ++
        CommandPicker.close(%EpicMet{card: card, epic: "conductor#300", head: "c0ffee2"}) ++
        CommandPicker.notify(%InputArrived{
          card: card,
          key: "comment:7",
          input: "new_comment",
          detail: "Go."
        }) ++
        Enum.map(
          CommandPicker.start_tech_lead(%TechLeadMissing{since: "1"}),
          &%{&1 | card: card}
        ) ++
        Enum.map(
          CommandPicker.tell_tech_lead(%ToDoChanged{
            fingerprint: "v1:1",
            count: 1,
            text: "one item",
            at: "2026-12-05 3:00 PM EST"
          }),
          &%{&1 | card: card}
        ) ++
        Enum.map(
          CommandPicker.redraw(%DependenciesChanged{
            dependencies: %Dependencies{
              cards: %{},
              milestone: %{title: "Feature parity", open: 0, closed: 0}
            }
          }),
          &%{&1 | card: card}
        ) ++
        [
          %{
            command: :write_settings,
            card: card,
            fingerprint: "#{card}:grant-1-start",
            lifted: []
          },
          # The API keeps the restart of the TechLead from its hand-off (conductor#291). Its key is `tech-lead`;
          # here it names the test's Card, so the step reads its job back with the others.
          %{
            command: :restart_tech_lead,
            card: card,
            fingerprint: "tech-lead:restart_tech_lead:1",
            handoff: nil,
            model: nil,
            tool: nil
          },
          # The API keeps the add of a filed Card to Draft, with the time of the request (conductor#311, conductor#714).
          %{command: :put_in_draft, card: card, fingerprint: "#{card}:put_in_draft:1"},
          # The API keeps the link and the unlink of a blocker, with the blocker and the time of the request
          # (conductor#338).
          %{
            command: :link_blocker,
            card: card,
            blocker: "app-template#35",
            fingerprint: "#{card}:link_blocker:app-template#35:1"
          },
          %{
            command: :unlink_blocker,
            card: card,
            blocker: "app-template#35",
            fingerprint: "#{card}:unlink_blocker:app-template#35:1"
          },
          # The API keeps the move of a Card into Build on the Owner's grant, with the grant's id (conductor#325).
          %{command: :move_into_build, card: card, fingerprint: "#{card}:move_into_build:1"},
          # The API keeps the approval of the merge of an Irreversible Card on the Owner's grant, with the grant's id
          # and the Owner's line (conductor#652).
          %{
            command: :approve_merge,
            card: card,
            fingerprint: "#{card}:approve_merge:1",
            line: "merge #{card}"
          },
          # The API keeps the restart of one Engineer, with the time of the request (conductor#212).
          %{
            command: :restart_engineer,
            card: card,
            fingerprint: "#{card}:restart_engineer:1",
            model: nil,
            tool: nil
          }
        ]

    # The Build queue picks the start of the Engineer, with one fingerprint for the Card (conductor#103, conductor#203);
    # ObanUniqueJob keeps each Command once, so the list keeps it once too.
    {:ok, Map.put(state, :commands, Enum.uniq_by(commands, &{&1.command, &1.fingerprint}))}
  end

  defwhen ~r/^ObanUniqueJob keeps it as a job and reads the job back\z/, _vars, state do
    Enum.each(state.commands, &ObanUniqueJob.enqueue(&1, "A law test enqueues it."))

    jobs =
      Repo.all(
        from(job in Oban.Job,
          where: fragment("json_extract(?, '$.card')", job.args) == ^state.card,
          order_by: job.id
        )
      )

    {:ok, Map.put(state, :jobs, jobs)}
  end

  defthen ~r/^ObanUniqueJob runs the Command module of that name, and both modules read the names from one list\z/,
          _vars,
          state do
    # Both modules read the names from one list: the CommandPicker and the API pick each name of it, and no other.
    assert state.commands |> Enum.map(& &1.command) |> Enum.sort() ==
             Enum.sort(CommandNames.all())

    assert length(state.jobs) == length(CommandNames.all())

    for job <- state.jobs do
      name = String.to_existing_atom(job.args["command"])
      module = Module.concat(Conductor.Commands, Macro.camelize(Atom.to_string(name)))

      expect(module, :run, fn %Scope{}, params ->
        send(self(), {:ran, name, params[:card] || params[:account]})
        :ok
      end)

      assert ObanUniqueJob.perform(job) == :ok
      assert_received {:ran, ^name, card}
      assert card == state.card
    end
  end

  defgiven ~r/^a change to the CommandPicker that breaks one law\z/, _vars, state do
    # The merge names its fingerprint as the commit to merge, not the Event's head, so Gitea would merge a commit
    # that CI did not check.
    {:ok,
     Map.put(
       state,
       :change,
       {"command: @merge_pull_request,\n           card: card,\n           fingerprint: fingerprint,\n           head: head,",
        "command: @merge_pull_request,\n           card: card,\n           fingerprint: fingerprint,\n           head: fingerprint,"}
     )}
  end

  defwhen ~r/^CI runs\z/, _vars, state do
    {old, new} = state.change
    {:ok, Map.put(state, :result, Laws.verify_broken(old, new))}
  end

  defthen ~r/^the laws job fails and names the law\z/, _vars, state do
    assert {:error, failed} = state.result
    assert Map.keys(failed) == [:merge_only_in_review_at_head]
    assert Laws.message(failed) =~ "law merge_only_in_review_at_head failed"
  end

  # A change of the open Stop of `card` that the Owner sees (conductor#83), of a Stop that the Owner ends, so a Delay
  # emails the Owner (conductor#650).
  defp stop_changed(card, change),
    do: %StopChanged{
      card: card,
      stop: 1,
      change: change,
      comment: "A Delay.",
      cause: "owner-decision",
      ender: "owner"
    }
end
