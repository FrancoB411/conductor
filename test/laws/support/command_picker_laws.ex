defmodule Conductor.Laws.CommandPicker do
  @moduledoc """
  The laws of the CommandPicker (conductor#64). Lynx states each law as a Lean theorem: for every input that
  `requires:` accepts, `expects:` returns `true`. Lean checks the proof of each theorem. The laws job of CI verifies
  them with `Conductor.Laws.verify/0` (`MIX_ENV=laws mix test --only laws`).

  `requires:` accepts every Event as the StateKeeper makes it: the types of `t:Conductor.Core.Events.CardChanged.t/0`,
  with a Stage of the four. Each law is also a function: it returns `true` for an input where the law holds, and it
  raises where it does not.
  """

  # Its own top-level boundary: only the laws tests call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Core],
    exports: []

  use Lynx.Laws

  alias Conductor.Core.CommandPicker
  alias Conductor.Core.Events.CardChanged

  # Each Stage with the fix of a Check that stops a Card there (`stops/0`, conductor#473). The search for shortcut tags
  # and the code review stop a Card in Build only, right after its first green CI (conductor#630).
  @stops [
    {:build, :fresh_start},
    {:build, :find_shortcuts},
    {:build, :notify_engineer},
    {:build, :review_code},
    {:build, :tell_engineer},
    {:build, :update_branch},
    {:review, :merge_pull_request}
  ]

  # docs/laws/core.md, Law 2.2.3 (conductor#408): the picker gives the merge if and only if the Card is in Review, the
  # fix is the merge and the fingerprint is a binary; the merge names the Event's Card, fingerprint and head.
  law(merge_only_in_review_at_head(card, stage, fix, fingerprint, column, head, failed_commits),
    requires:
      event?(card, stage, fix, fingerprint) and pull_request?(column, head, failed_commits),
    expects:
      merges_right?(
        CommandPicker.pick(
          card
          |> event(stage, fix, fingerprint)
          |> pull_request(column, head, failed_commits)
        ),
        merge?(stage, fix, fingerprint),
        card,
        fingerprint,
        head
      ),
    proof: ~LEAN"""
    exact MergeOnlyInReviewAtHead.proof card stage fix fingerprint column head failed_commits requires
    """
  )

  law(
    at_most_one_command_of_each_kind(card, stage, fix, fingerprint, column, head, failed_commits),
    requires:
      event?(card, stage, fix, fingerprint) and pull_request?(column, head, failed_commits),
    expects:
      one_of_each_kind?(
        CommandPicker.pick(
          card
          |> event(stage, fix, fingerprint)
          |> pull_request(column, head, failed_commits)
        )
      ),
    proof: ~LEAN"""
    exact AtMostOneCommandOfEachKind.proof card stage fix fingerprint column head failed_commits requires
    """
  )

  # conductor#548, the law AtMostOneCommandOfEachKind for the Build queue: for any `BuildQueue` Event as the
  # StateKeeper makes it (Cards by name, two counts, and a list of repos of any shape), `admit/1` gives at most one
  # `update_branch` for each repo of its merge queue, only for the head of that repo's order, and none for a repo whose
  # turn a Card holds. The updates come in the order of the repos, so `turns?/2` reads each repo once, and the starts
  # of the Engineers give no update.
  law(
    at_most_one_command_of_each_kind_per_repo(waiting, running, limit, merging),
    requires: binaries?(waiting) and is_integer(running) and is_integer(limit) and list?(merging),
    expects:
      turns?(
        updates_of(
          CommandPicker.admit(%{
            waiting: waiting,
            running: running,
            limit: limit,
            merging: merging
          })
        ),
        merging
      ),
    proof: ~LEAN"""
    exact AtMostOneCommandOfEachKind.queue_proof waiting running limit merging requires
    """
  )

  law(move_carries_its_column(card, stage, column),
    requires: is_binary(card) and stage?(stage) and column?(column),
    expects:
      moves_carry?(
        CommandPicker.pick(%CardChanged{card: card, stage: stage, column: column}),
        column_of(stage)
      ),
    proof: ~LEAN"""
    exact MoveCarriesItsColumn.proof card stage column requires
    """
  )

  # conductor#525, the law LaterFollowsTheStageOrder: `later?/2` puts a Stage after the column of each earlier Stage,
  # and never after its own column or the column of a later Stage. It is the one column order of Conductor:
  # `Conductor.Core.Events.behind?/2` reads it too, and `test/laws/command_picker_laws_test.exs` checks that with a
  # property.
  law(later_follows_the_stage_order(stage, other),
    requires: stage?(stage) and stage?(other),
    expects: CommandPicker.later?(stage, column_of(other)) == place(stage) > place(other),
    proof: ~LEAN"""
    exact LaterFollowsTheStageOrder.proof stage other requires
    """
  )

  # conductor#473, the law RunAgainRunsTheFix: at each Stage where a Check stops a Card, an Event that names the Check's
  # fix with a fingerprint and a commit gives that fix, so a request to run the Check again runs it, keyed with the time
  # of the request (`Conductor.Core.Events.CheckRanAgain`). While CI failed on two or more commits, the Fresh Start
  # replaces the tell of red CI and of a stale Epic test (card-lifecycle.md, "The Fresh Start"). The property of
  # `test/laws/run_again_runs_the_fix_test.exs` checks the walk and its Events with the same law.
  law(run_again_runs_the_fix(card, stage, fix, fingerprint, column, head, failed_commits),
    requires:
      event?(card, stage, fix, fingerprint) and pull_request?(column, head, failed_commits) and
        is_binary(fingerprint) and is_binary(head) and stops?(stage, fix),
    expects:
      runs?(
        fix_commands(
          card
          |> event(stage, fix, fingerprint)
          |> pull_request(column, head, failed_commits)
        ),
        fix
      ),
    proof: ~LEAN"""
    exact RunAgainRunsTheFix.proof card stage fix fingerprint column head failed_commits requires
    """
  )

  @doc """
  Each Stage with the fix Command of a Check that stops a Card at that Stage: the fix of each Check of a Transition at
  the Stage the Transition starts from. `CodeReviewPassed` is a Check of `BuildToReview` (conductor#630), so the code
  review stops a Card in Build only. The laws test compares it with the Transitions.
  """
  @spec stops() :: [{atom(), atom()}]
  def stops, do: @stops

  # An Event as the StateKeeper makes it, in two parts: the Card's walk, and its Board column and pull request.
  defp event?(card, stage, fix, fingerprint),
    do: is_binary(card) and stage?(stage) and is_atom(fix) and nil_or_binary?(fingerprint)

  defp pull_request?(column, head, failed_commits),
    do: column?(column) and nil_or_binary?(head) and binaries?(failed_commits)

  defp event(card, stage, fix, fingerprint),
    do: %CardChanged{card: card, stage: stage, fix: fix, fingerprint: fingerprint}

  defp pull_request(event, column, head, failed_commits),
    do: %{event | column: column, head: head, failed_commits: failed_commits}

  defp stage?(stage), do: stage in [:draft, :build, :review, :done]

  defp column?(column), do: nil_or_binary?(column)

  defp nil_or_binary?(value), do: is_nil(value) or is_binary(value)

  defp binaries?([]), do: true
  defp binaries?([head | tail]), do: is_binary(head) and binaries?(tail)
  defp binaries?(_other), do: false

  # True when `fix` stops a Card at `stage`: one clause for each pair of `stops/0`.
  for {stage, fix} <- @stops, do: defp(stops?(unquote(stage), unquote(fix)), do: true)

  defp stops?(_stage, _fix), do: false

  # The Commands of a CheckRanAgain Event come from both pick/1 and update/1 (conductor#204).
  defp fix_commands(event), do: CommandPicker.pick(event) ++ CommandPicker.update(event)

  # True when `commands` hold a Command of `fix`, or the Fresh Start that replaces it.
  defp runs?(commands, fix),
    do: kind_in?(fix, commands) or (replaced?(fix) and kind_in?(:fresh_start, commands))

  defp replaced?(:tell_engineer), do: true
  defp replaced?(:notify_engineer), do: true
  defp replaced?(_fix), do: false

  # True when the Event of `stage`, `fix` and `fingerprint` names the merge: a Card in Review whose fix is the merge,
  # with a fingerprint.
  defp merge?(:review, :merge_pull_request, fingerprint), do: is_binary(fingerprint)
  defp merge?(_stage, _fix, _fingerprint), do: false

  # True when `commands` holds one merge that names `card`, `fingerprint` and `head` if `merge` is true, and no merge
  # if it is false.
  defp merges_right?([], merge, _card, _fingerprint, _head), do: not merge

  defp merges_right?(
         [%{command: :merge_pull_request} = command | rest],
         merge,
         card,
         fingerprint,
         head
       ),
       do: merge and names?(command, card, fingerprint, head) and no_merge?(rest)

  defp merges_right?([_command | rest], merge, card, fingerprint, head),
    do: merges_right?(rest, merge, card, fingerprint, head)

  defp names?(%{card: card, fingerprint: fingerprint, head: head}, card, fingerprint, head),
    do: true

  defp names?(_command, _card, _fingerprint, _head), do: false

  # True when no Command of `commands` is the merge.
  defp no_merge?([]), do: true
  defp no_merge?([%{command: :merge_pull_request} | _rest]), do: false
  defp no_merge?([_command | rest]), do: no_merge?(rest)

  # True when `commands` holds at most three Commands, and no two of the same kind.
  defp one_of_each_kind?(commands), do: length(commands) <= 3 and unique_kinds?(commands)

  defp unique_kinds?([]), do: true

  defp unique_kinds?([%{command: kind} | rest]),
    do: not kind_in?(kind, rest) and unique_kinds?(rest)

  defp kind_in?(_kind, []), do: false
  defp kind_in?(kind, [%{command: kind} | _rest]), do: true
  defp kind_in?(kind, [_command | rest]), do: kind_in?(kind, rest)

  # True when `term` is a proper list.
  defp list?([]), do: true
  defp list?([_head | tail]), do: list?(tail)
  defp list?(_term), do: false

  # The `update_branch` Commands of `commands`, in their order.
  defp updates_of([]), do: []
  defp updates_of([%{command: :update_branch} = update | rest]), do: [update | updates_of(rest)]
  defp updates_of([_command | rest]), do: updates_of(rest)

  # True when `updates` hold, in the order of the repos of `merging`, one update for the head of the order of each
  # repo whose turn no Card holds, and nothing else: no update for a repo that a Card holds, for a repo with no Card,
  # or for a Card behind the head.
  defp turns?(updates, [%{order: [%{card: card, head: head} | _behind], held: false} | repos]),
    do: head_first?(updates, card, head, repos)

  defp turns?(updates, [_repo | repos]), do: turns?(updates, repos)
  defp turns?([], []), do: true
  defp turns?(_updates, _merging), do: false

  defp head_first?([%{card: card, head: head} | rest], card, head, repos), do: turns?(rest, repos)
  defp head_first?(_updates, _card, _head, _repos), do: false

  # True when each move_card Command of `commands` carries `column` as its own value.
  defp moves_carry?([], _column), do: true

  defp moves_carry?([%{command: :move_card, column: carried} | rest], column),
    do: carried == column and moves_carry?(rest, column)

  defp moves_carry?([%{command: :move_card} | _rest], _column), do: false
  defp moves_carry?([_command | rest], column), do: moves_carry?(rest, column)

  # The place of each Stage in the order of the Stages, as the Board shows its columns from left to right.
  defp place(:draft), do: 0
  defp place(:build), do: 1
  defp place(:review), do: 2
  defp place(:done), do: 3

  defp column_of(:draft), do: "Draft"
  defp column_of(:build), do: "Build"
  defp column_of(:review), do: "Review"
  defp column_of(:done), do: "Done"
end
