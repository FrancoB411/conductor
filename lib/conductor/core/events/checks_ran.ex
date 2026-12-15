defmodule Conductor.Core.Events.ChecksRan do
  @moduledoc """
  The Event the StateKeeper publishes when the walk of a Card with a pull request ran Checks whose results differ from
  those of its last walk, or ran them on a new commit (conductor#54). It holds the newest commit of the pull request,
  each Check the walk ran after `DraftToBuild`, in order, by the last part of its module name (such as `CIGreen`) with
  its result (`"pass"`, `"fail"` or `"wait"`), and the hash of those results. From it the CommandPicker picks the
  PostChecks Command, which posts each result on that commit as one commit status.

  `of/3` makes it. A walk with the same Facts gives the same Checks and results, so it gives no Event.
  """

  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle

  @type t :: %__MODULE__{
          card: String.t(),
          head: String.t(),
          checks: [%{required(String.t()) => String.t()}],
          hash: String.t()
        }

  @enforce_keys [:card, :head, :checks, :hash]
  defstruct [:card, :head, :checks, :hash]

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

      {{head, [_first | _rest] = checks}, _before} ->
        [%__MODULE__{card: card, head: head, checks: checks, hash: Fingerprinter.hash(checks)}]

      _none ->
        []
    end
  end

  # The newest commit of the pull request and each Check the walk ran on it, by name, with its result; nil with no
  # commit.
  defp posted(facts, results) do
    case get_in(facts, [:pull_request, Access.key(:head)]) do
      head when is_binary(head) ->
        {head,
         for {check, result} <- Lifecycle.ran(facts, results) do
           %{
             "check" => check |> Module.split() |> List.last(),
             "result" => Atom.to_string(result)
           }
         end}

      _no_commit ->
        nil
    end
  end
end
