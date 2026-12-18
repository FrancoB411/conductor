defmodule Conductor.Core.Events.ChecksRan do
  @moduledoc """
  The Event the StateKeeper publishes when the walk of a Card with a pull request ran Checks whose results differ from
  those of its last walk, or ran them on a new commit (conductor#54). It holds the newest commit of the pull request,
  each Check the walk ran after `DraftToBuild`, in order, by the last part of its module name (such as `CIGreen`) with
  its result (`"pass"`, `"fail"` or `"wait"`), and the hash of those results. From it the CommandPicker picks the
  PostChecks Command, which posts each result on that commit as one commit status.

  `of/3` makes it. A walk with the same Facts gives the same Checks and results, so it gives no Event.

  For a merged pull request, `head` is the merge commit on master, and the one Check is `Shipped` (conductor#514): so
  Conductor posts `conductor/Shipped` on the merge commit. When `Shipped` fails, `warning` holds the text of the
  warning on the Card, which names each red status of the merge commit, and the hash covers it; nil otherwise.
  """

  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle
  alias Conductor.Core.Lifecycle.Checks.Shipped

  @type t :: %__MODULE__{
          card: String.t(),
          head: String.t(),
          checks: [%{required(String.t()) => String.t()}],
          hash: String.t(),
          warning: String.t() | nil
        }

  @enforce_keys [:card, :head, :checks, :hash]
  defstruct [:card, :head, :checks, :hash, warning: nil]

  @doc """
  The Event of `card` when its Facts and saved Check results go from `{saved, saved_results}` to `{facts, results}`:
  one when the Card's pull request has a newest commit, the walk ran a Check after `DraftToBuild` (`Lifecycle.ran/2`),
  and the commit or the results of those Checks changed. None otherwise.
  """
  @spec of(String.t(), {map(), Lifecycle.results()}, {map(), Lifecycle.results()}) :: [t()]
  def of(card, {saved, saved_results}, {facts, results}) do
    case {posted(facts, results), posted(saved, saved_results)} do
      {same, same} ->
        []

      {{head, [_first | _rest] = checks, nil}, _before} ->
        [%__MODULE__{card: card, head: head, checks: checks, hash: Fingerprinter.hash(checks)}]

      {{head, [_first | _rest] = checks, warning}, _before} ->
        [
          %__MODULE__{
            card: card,
            head: head,
            checks: checks,
            hash: Fingerprinter.hash([checks, warning]),
            warning: warning
          }
        ]

      _none ->
        []
    end
  end

  # The commit to post on, each Check the walk ran, by name, with its result, and the warning of a failed Shipped; nil
  # with no commit. The commit is the newest commit of an open pull request, and the merge commit of a merged one.
  defp posted(facts, results) do
    case commit(facts[:pull_request]) do
      commit when is_binary(commit) ->
        ran = Lifecycle.ran(facts, results)

        {commit,
         for {check, result} <- ran do
           %{
             "check" => check |> Module.split() |> List.last(),
             "result" => Atom.to_string(result)
           }
         end, warning(facts.pull_request, ran)}

      _no_commit ->
        nil
    end
  end

  defp commit(%{merged: true, merge_commit: commit}), do: commit
  defp commit(%{head: head}), do: head
  defp commit(_none), do: nil

  # The warning of a red merge commit (conductor#514): Shipped failed, and the Card still moves to Done.
  defp warning(%{merged: true, merge_commit: commit, merge_failed: failed}, [{Shipped, :fail}]) do
    named = if failed == [], do: "a status", else: Enum.map_join(failed, ", ", &"`#{&1}`")

    "Shipped failed: the smoke tests are red on the merge commit #{commit} on master: #{named} failed. " <>
      "The Card stays in Done; check the change in production, then run Shipped again with run_check_again."
  end

  defp warning(_pull_request, _ran), do: nil
end
