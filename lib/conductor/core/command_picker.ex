defmodule Conductor.Core.CommandPicker do
  @moduledoc """
  Picks the next Commands from each Event (guides/architecture/modules.md, section 5). The Event is its only input, and
  the Commands are its only output; the EventBus hands them to ObanUniqueJob, which drops a repeat.

  One Event gives up to three Commands:
  - the fix Command that the Event names, when it has a fingerprint (`:start_engineer`; `:tell_engineer` only when CI
    failed on fewer than two commits of the pull request, so the Engineer never gets it with a Fresh Start for one
    Event; and `:merge_pull_request` only when the caller passes `merge?: true`). MergePullRequest names the newest
    commit of the pull request (`:head`), so the GitHost merges the commit that CI checked;
  - `:fresh_start`, when CI failed on two or more commits of the Card's pull request and the Card is in Build. Its
    fingerprint is `<card>:fresh-start:<commit>`, with the newest failed commit, so the Engineer gets one Fresh Start
    for each failed commit after the first (guides/architecture/card-lifecycle.md, "The Fresh Start");
  - `:move_card`, when the Card's Stage is later than its Board column. Its fingerprint is `<card>:<stage>`, so a Card
    moves into the column of each Stage once. The move goes forward only, never back
    (guides/architecture/card-lifecycle.md, "Board sync").
  """

  alias Conductor.Core.Events.CardChanged

  @typedoc """
  A picked Command: its name, its Card, the fingerprint by which ObanUniqueJob drops a repeat, and for the merge, the
  commit it merges.
  """
  @type command :: %{
          required(:command) => atom(),
          required(:card) => String.t(),
          required(:fingerprint) => String.t(),
          optional(:head) => String.t()
        }

  # The Board column of each Stage, in the order of the Stages.
  @columns [draft: "Draft", build: "Build", review: "Review", done: "Done"]

  @doc "The Commands for `event`: its fix Command when it has a fingerprint, and the move to the column of its Stage."
  @spec pick(CardChanged.t(), keyword()) :: [command()]
  def pick(%CardChanged{} = event, opts \\ []),
    do: fix(event, Keyword.get(opts, :merge?, false)) ++ fresh_start(event) ++ move(event)

  @doc ~s{The column that the move with `fingerprint`, `<card>:<stage>`, moves its Card into, such as `"Review"`.}
  @spec move_column(String.t()) :: String.t()
  def move_column(fingerprint) do
    stage = fingerprint |> String.split(":") |> List.last()

    Enum.find_value(@columns, fn {name, column} ->
      if Atom.to_string(name) == stage, do: column
    end)
  end

  defp fix(%CardChanged{fix: :start_engineer, fingerprint: fingerprint} = event, _merge?)
       when is_binary(fingerprint),
       do: [%{command: :start_engineer, card: event.card, fingerprint: fingerprint}]

  defp fix(%CardChanged{fix: :merge_pull_request, fingerprint: fingerprint} = event, true)
       when is_binary(fingerprint),
       do: [
         %{
           command: :merge_pull_request,
           card: event.card,
           fingerprint: fingerprint,
           head: event.head
         }
       ]

  # The Fresh Start of two or more red commits replaces the prompt of a red CI (guides/architecture/card-lifecycle.md).
  defp fix(
         %CardChanged{fix: :tell_engineer, fingerprint: commit, failed_commits: failed} = event,
         _merge?
       )
       when is_binary(commit) and length(failed) < 2,
       do: [%{command: :tell_engineer, card: event.card, fingerprint: commit}]

  defp fix(%CardChanged{}, _merge?), do: []

  defp fresh_start(%CardChanged{
         card: card,
         stage: :build,
         failed_commits: [_first, _second | _] = failed
       }),
       do: [
         %{
           command: :fresh_start,
           card: card,
           fingerprint: "#{card}:fresh-start:#{List.last(failed)}"
         }
       ]

  defp fresh_start(%CardChanged{}), do: []

  defp move(%CardChanged{card: card, stage: stage, column: column}) do
    if later?(stage, column),
      do: [%{command: :move_card, card: card, fingerprint: "#{card}:#{stage}"}],
      else: []
  end

  # True when `stage` comes after `column`; false for a column of no Stage, or one the Board Sensor has not read.
  defp later?(stage, column) do
    order = Keyword.keys(@columns)

    case Enum.find_index(@columns, &(elem(&1, 1) == column)) do
      nil -> false
      index -> Enum.find_index(order, &(&1 == stage)) > index
    end
  end
end
