defmodule Conductor.Laws.CommandPickerTest do
  @moduledoc """
  The laws job of CI (conductor#64): Lean checks the proof of each law of the CommandPicker, for every Event. The
  default `mix test` leaves these tests out; `MIX_ENV=laws mix test --only laws` runs them, in `nix develop`, where Elan
  is.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events
  alias Conductor.Core.Events.BuildQueue
  alias Conductor.Core.Events.CardChanged
  alias Conductor.Core.Events.WorkEnded
  alias Conductor.Core.Facts
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.MasterCurrent
  alias Conductor.Core.Lifecycle.Checks.NoConflicts
  alias Conductor.Core.Lifecycle.Transitions.BuildToReview
  alias Conductor.Core.Lifecycle.Transitions.DraftToBuild
  alias Conductor.Core.Lifecycle.Transitions.ReviewToDone
  alias Conductor.LawCases
  alias Conductor.Laws
  alias Conductor.Runtime.CommandModules
  alias Conductor.Test.CoreGenerators

  # Each test carries its own tag: :laws, or :law_mutants for a test of a broken copy (conductor#613). A module tag
  # :laws would also select each broken copy.
  # Lean takes about 15 seconds for the laws, and longer with no cache.
  @moduletag timeout: 600_000

  @tag :laws
  test "Lean checks the proof of each law of the CommandPicker" do
    assert Laws.verify() == :ok
  end

  @tag :law_mutants
  # Unit: a copy of the CommandPicker whose move always carries the Draft column, not the column of its Stage.
  test "a copy of the CommandPicker that breaks one law fails that law only" do
    assert {:error, failed} =
             Laws.verify_broken("column: column_of(stage)", "column: column_of(:draft)")

    assert Map.keys(failed) == [:move_carries_its_column]
  end

  @tag :laws
  # conductor#473: the law RunAgainRunsTheFix holds for each Check with a fix, at the Stage of its Transition. The code
  # review is a fix of BuildToReview since conductor#630, so the table needs no extra row for it.
  test "the table of the law RunAgainRunsTheFix holds the fix of each Check at the Stage of its Transition" do
    checks =
      for transition <- [DraftToBuild, BuildToReview, ReviewToDone],
          check <- transition.checks(),
          check.fix() != nil,
          uniq: true,
          do: {transition.from(), check.fix()}

    assert Enum.sort(Laws.stops()) == Enum.sort(checks)
  end

  @tag :law_mutants
  # Unit: a copy of the CommandPicker that picks the code review in Review only, as before conductor#473: its clause for
  # Build becomes a second clause for Review.
  test "a copy of the CommandPicker with no code review in Build fails the law RunAgainRunsTheFix only" do
    assert {:error, failed} =
             Laws.verify_broken(
               "stage: :build,\n         fix: :review_code,",
               "stage: :review,\n         fix: :review_code,"
             )

    assert Map.keys(failed) == [:run_again_runs_the_fix]
  end

  @tag :law_mutants
  # Unit: a copy of the CommandPicker that puts Review before Build in its column order (conductor#525).
  test "a copy of the CommandPicker with a wrong column order fails the law LaterFollowsTheStageOrder only" do
    assert {:error, failed} =
             Laws.verify_broken(~s({:review, "Review", 2}), ~s({:review, "Review", 0}))

    assert Map.keys(failed) == [:later_follows_the_stage_order]
  end

  @tag :law_mutants
  # Unit: a copy of the CommandPicker whose merge queue also updates the head of a repo whose turn a Card holds
  # (conductor#548). The lemmas of the law sit in the namespace AtMostOneCommandOfEachKind, so a failed lemma names the
  # two laws of that namespace, and no other law.
  test "a copy of the CommandPicker that updates a held repo fails the law of the merge queue" do
    assert {:error, failed} =
             Laws.verify_broken("held: false} | repos]),", "held: _held} | repos]),")

    assert :at_most_one_command_of_each_kind_per_repo in Map.keys(failed)

    assert Map.keys(failed) --
             [
               :at_most_one_command_of_each_kind,
               :at_most_one_command_of_each_kind_per_repo
             ] == []
  end

  @tag :laws
  # conductor#654: "The Engineer limit bounds every start". `after_end/2` keys each start of `admit/1` by the session
  # that it follows, and changes nothing else: the same Commands, for the same Cards, in the same order. So the laws of
  # `admit/1` hold for each start after an end too, and no two ends of one Card share a key.
  property "after_end/2 changes only the key of each start, so the Engineer limit bounds every start" do
    check all(
            waiting <- uniq_list_of(map(integer(1..400), &"conductor##{&1}"), max_length: 8),
            ended <- list_of(member_of([nil, "7", "41"]), length: length(waiting)),
            running <- integer(0..6),
            limit <- integer(1..6),
            max_runs: LawCases.max_runs(2_000)
          ) do
      ends = for {card, id} <- Enum.zip(waiting, ended), id, into: %{}, do: {card, id}
      queue = %{waiting: waiting, running: running, limit: limit, merging: [], ends: ends}
      admitted = CommandPicker.admit(queue)
      keyed = CommandPicker.after_end(admitted, queue)

      assert running + length(keyed) <= max(limit, running)

      assert Enum.map(keyed, &Map.delete(&1, :fingerprint)) ==
               Enum.map(admitted, &Map.delete(&1, :fingerprint))

      for %{card: card, fingerprint: key} <- keyed do
        assert key ==
                 if(ends[card],
                   do: card <> ":start_engineer:" <> ends[card],
                   else: card <> ":start_engineer"
                 )
      end
    end
  end

  @tag :laws
  # conductor#741: each session of a Card whose work is over gets one stop. For any two sessions of a Card, the stop of
  # `stop/1` keyed by `after_end/2` has one key for one session, so ObanUniqueJob drops each repeat, and another key for
  # another session, so it never drops the stop of a second Engineer. The key is all that changes. Lynx translates
  # neither function, so this property is the law.
  property "the stop of a Card has one key for each session that it ends" do
    check all(
            number <- positive_integer(),
            why <- member_of([:done, :off_board, :closed]),
            engineer? <- boolean(),
            id <- integer(1..100_000),
            # `nil` or a later session, so the two always differ: a `uniq_list_of` with `nil` in half of its draws
            # raised TooManyDuplicatesError at random (conductor#756).
            other <- one_of([nil, map(integer(1..100_000), &(id + &1))]),
            max_runs: LawCases.max_runs(500)
          ) do
      card = "conductor##{number}"
      sessions = [id, other]
      picked = CommandPicker.stop(%WorkEnded{card: card, why: why, engineer?: engineer?})

      [first, second] =
        for id <- sessions do
          ends = if id, do: %{card => "#{id}"}, else: %{}
          assert [stop] = keyed = CommandPicker.after_end(picked, %{ends: ends})
          assert keyed == CommandPicker.after_end(picked, %{ends: ends})

          assert [Map.delete(stop, :fingerprint)] ==
                   Enum.map(picked, &Map.delete(&1, :fingerprint))

          stop.fingerprint
        end

      assert first != second
    end
  end

  @tag :laws
  # conductor#674: "An Engineer gets a Fresh Start only for a failure it can fix". For any Event as the StateKeeper
  # makes it, whose red newest commit has failed jobs that each name an Owner step (`owner_step`), `pick/1` gives no
  # TellEngineer and no Fresh Start of red CI: only the Owner clears that failure. A Fresh Start of a failed code review
  # is the fix of another Check, so it stays. Each other Command stays as the same Event with no Owner step picks it.
  # The Lean laws of `pick/1` read Events with no Owner step, so this law is a property over every Event.
  property "an Engineer gets a Fresh Start only for a failure it can fix" do
    check all(
            event <- card_changed(),
            step <- string(:printable, min_length: 1),
            max_runs: LawCases.max_runs(2_000)
          ) do
      owner = %{event | owner_step: step}
      picked = CommandPicker.pick(owner)
      seen = inspect({owner, picked})

      refute Enum.any?(picked, &(&1.command == :tell_engineer)), seen

      assert for(%{command: :fresh_start} = command <- picked, do: command) ==
               for(
                 %{command: :fresh_start, review: _review} = command <-
                   CommandPicker.pick(event),
                 do: command
               ),
             seen

      # Each other Command stays as the Event with no Owner step picks it.
      assert Enum.reject(picked, &(&1.command == :fresh_start)) ==
               Enum.reject(
                 CommandPicker.pick(event),
                 &(&1.command in [:tell_engineer, :fresh_start])
               ),
             seen
    end
  end

  @tag :laws
  # conductor#587: "Events and the CommandPicker use one column order", and each module reads the Board columns from
  # `columns/2`. For any two Stages, `columns/2` gives each column that `later?/2` puts from the first Stage to the
  # second, both in, and no other column; each column of the list comes after the one before it.
  property "CommandPicker.columns/2 keeps the order of later?/2, with no column of a Stage outside the two" do
    stages = [:draft, :build, :review, :done]
    column = fn stage -> stage |> CommandPicker.columns(stage) |> hd() end

    check all(
            from <- member_of(stages),
            to <- member_of(stages),
            max_runs: LawCases.max_runs(100)
          ) do
      columns = CommandPicker.columns(from, to)

      # A column is in the list when its Stage is neither before `from` nor after `to`.
      assert columns ==
               for(
                 stage <- stages,
                 not CommandPicker.later?(from, column.(stage)),
                 not CommandPicker.later?(stage, column.(to)),
                 do: column.(stage)
               )

      # Each column of the list comes after the one before it.
      for {earlier, later} <- Enum.zip(columns, Enum.drop(columns, 1)) do
        [stage] = for stage <- stages, column.(stage) == later, do: stage
        assert CommandPicker.later?(stage, earlier)
      end
    end
  end

  @tag :laws
  # conductor#574, the law FixKeyNamesEveryInput: "A fix Command runs once for each new input (its fingerprint)". Each
  # fix Command that `pick/1`, `update/1` or `admit/1` gives carries `fix: true` and each param that its module declares
  # as its input (`use Conductor.Command, input:`). ObanUniqueJob keys it with the Fingerprinter's hash of its name and
  # those params (`Fingerprinter.key/2`): a change of any one input param gives a new key, and the same params give the
  # same key. Each other param is context, such as the Card text that card conductor#526 adds: a change of it gives the
  # same key, so an edit of the Card runs no fix again. A fix Command with no mark would keep the key it carries, which
  # no input changes. Lynx models no SHA-256, so this law is a property, not a Lean theorem.
  property "FixKeyNamesEveryInput: each fix Command of pick/1 and update/1 has a key that each input changes, and no context" do
    check all(event <- card_changed(), max_runs: LawCases.max_runs(1_000)) do
      for command <- CommandPicker.pick(event) ++ CommandPicker.update(event),
          command.command == event.fix,
          do: assert_keys_every_param(command)
    end
  end

  @tag :laws
  property "FixKeyNamesEveryInput: each update of the merge queue of admit/1 has a key that each input changes, and no context" do
    check all(merging <- list_of(repo(), max_length: 3), max_runs: LawCases.max_runs(500)) do
      for command <-
            CommandPicker.admit(%{waiting: [], running: 0, limit: 1, merging: merging}),
          do: assert_keys_every_param(command)
    end
  end

  @tag :laws
  # conductor#574: the update of a branch names the newest commit of master that the branch lacks. For any Facts whose
  # walk stops at NoConflicts, whose fix the Card's own Event picks, or at MasterCurrent, whose fix the merge queue
  # picks (conductor#548), a change of only `behind` of the `pull_request` Fact gives a new key of the update.
  property "FixKeyNamesEveryInput: a new master commit gives the update of the branch a new key" do
    check all(
            {card, facts, saved} <- CoreGenerators.history(),
            max_runs: LawCases.max_runs(2_000)
          ) do
      {walk, _results} = Lifecycle.walk(card, facts, saved)

      if walk[:check] in [NoConflicts, MasterCurrent] and is_binary(Facts.head(facts)) do
        newer = %{facts | pull_request: %{facts.pull_request | behind: newer(facts)}}
        assert [key] = update_keys(card, facts, saved)
        assert [newer_key] = update_keys(card, newer, saved)
        refute newer_key == key
      end
    end
  end

  # Each fix Command carries the mark and each of its input params. Each input param is in its key, and no other param:
  # the Card names the job, and the fingerprint it carries only says that the fix runs.
  defp assert_keys_every_param(%{command: name} = command) do
    assert command[:fix] == true, "the fix Command #{inspect(command)} carries no `fix: true`"
    inputs = CommandModules.inputs(name)
    assert inputs != [], "the fix Command #{name} declares no input"

    assert inputs -- Map.keys(command) == [],
           "the fix Command #{inspect(command)} lacks an input of #{inspect(inputs)}"

    key = Fingerprinter.key(command, inputs)
    assert Fingerprinter.key(command, inputs) == key
    assert_inputs_change(command, inputs, key)
    assert_context_keeps(command, inputs, key)
  end

  defp assert_inputs_change(command, inputs, key) do
    for param <- inputs do
      refute Fingerprinter.key(Map.update!(command, param, &other/1), inputs) == key,
             "a new #{param} of #{inspect(command)} gives the same key"
    end
  end

  # A change of each context param, and a new one such as the Card text, gives the same key.
  defp assert_context_keeps(command, inputs, key) do
    context = Map.put(command, :text, "The Card text, edited.")

    for param <- Map.keys(context) -- [:command, :card, :fix | inputs] do
      assert Fingerprinter.key(Map.update!(context, param, &other/1), inputs) == key,
             "a new #{param} of #{inspect(command)}, which is no input, gives a new key"
    end
  end

  # A value other than `value`, of the same kind where it can be.
  defp other(value) when is_binary(value), do: value <> "'"
  defp other(value) when is_list(value), do: ["other" | value]
  defp other(nil), do: "other"
  defp other(value) when is_atom(value), do: :other_command

  # Any CardChanged Event with the fix of a Check at a Stage where it stops a Card, and any input of each fix.
  defp card_changed do
    gen(
      all(
        {stage, fix} <- member_of(Laws.stops()),
        fields <-
          fixed_map(%{
            card: text(),
            fingerprint: text(),
            head: maybe_text(),
            behind: maybe_text(),
            listed: list_of(text(), max_length: 3),
            scenarios: maybe_text(),
            failed_commits: list_of(text(), max_length: 2)
          })
      ),
      do: struct!(CardChanged, Map.merge(fields, %{stage: stage, fix: fix}))
    )
  end

  defp maybe_text, do: one_of([constant(nil), text()])

  # The merge queue of one repo, as `BuildQueue.merging/3` gives it.
  defp repo do
    gen(
      all(
        repo <- text(),
        order <- list_of(fixed_map(%{card: text(), head: text(), master: text()}), max_length: 2),
        held <- boolean()
      ),
      do: %{repo: repo, order: order, held: held}
    )
  end

  defp text, do: string(:alphanumeric, min_length: 1, max_length: 8)

  # A master commit newer than the one the branch lacks in `facts`.
  defp newer(%{pull_request: %{behind: behind}}), do: (behind || "master") <> "-newer"

  # The keys of the update of the branch that the walk of `facts` picks: from the Card's own Event at NoConflicts, or
  # from the merge queue at MasterCurrent.
  defp update_keys(card, facts, saved) do
    {walk, _results} = Lifecycle.walk(card, facts, saved)

    commands =
      case walk do
        %{check: NoConflicts} ->
          for %CardChanged{} = event <- Events.of_update(card, %{}, facts, nil, walk),
              command <- CommandPicker.update(event),
              do: command

        %{check: MasterCurrent} ->
          merging = BuildQueue.merging(%{card => %{walk: walk, facts: facts}}, [card], %{})
          CommandPicker.admit(%{waiting: [], running: 0, limit: 1, merging: merging})
      end

    for %{command: :update_branch} = command <- commands,
        do: Fingerprinter.key(command, CommandModules.inputs(:update_branch))
  end
end
