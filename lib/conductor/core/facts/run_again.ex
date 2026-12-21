defmodule Conductor.Core.Facts.RunAgain do
  @moduledoc """
  A Fact of the Owner's or the TechLead's Command `run_check_again` (conductor#204;
  guides/architecture/card-lifecycle.md, "Run a Check again"): run the Check `check` of a Card again, asked at `at`,
  in Unix seconds from the Clock, as text. The StateKeeper keeps the newest time of each Check of the Card as the
  Card's `:run_again` Fact. The walk then drops the saved result of that Check, and the CommandPicker keys the Check's
  fix Command with the time, so ObanUniqueJob runs the fix once more.

  `new/3` finds the Check by its name in the list of `Conductor.Core.Lifecycle`, so no text of a request becomes an
  atom.

  `answer/4` tells the Owner or the TechLead what the request did (conductor#473): it ran the Check's fix, or the Check
  ran again and passes; or it names why nothing runs. A request for a Check that the walk does not reach runs nothing
  and stays nothing: the StateKeeper keeps no such request, so it never runs a fix later, on Facts that nobody asked
  about.
  """

  alias Conductor.Core.Events.CheckRanAgain
  alias Conductor.Core.Fingerprinter
  alias Conductor.Core.Lifecycle

  @type t :: %__MODULE__{card: String.t(), check: module(), at: String.t()}

  @enforce_keys [:card, :check, :at]
  defstruct [:card, :check, :at]

  @doc """
  The Fact of a request at `at` to run the Check named `name`, such as `CodeReviewPassed`, of `card` again; or
  `{:error, {:unknown_check, names}}` for a name of no Check, with the name of each Check.
  """
  @spec new(String.t(), String.t(), integer()) ::
          {:ok, t()} | {:error, {:unknown_check, [String.t()]}}
  def new(card, name, at) do
    case List.keyfind(named(), name, 0) do
      {^name, check} -> {:ok, %__MODULE__{card: card, check: check, at: Integer.to_string(at)}}
      nil -> {:error, {:unknown_check, names()}}
    end
  end

  @doc """
  What `request` did, from the walk `walk` and the results `results` of the Card's Facts with the request, and the
  Events `events` of that walk:

  - `:ran`: the Events hold the Check's fix, keyed with the time of the request; or the Check ran again and passes; or
    the walk is done and ran the Check again, as it runs `Shipped` after a merge, whatever it gives (conductor#514).
  - `{:not_run, reason}`: the walk stops at the Check, but its fix has nothing to run on these Facts.
  - `{:not_reached, reason}`: the walk stops before the Check, or the Card is done, so the Check does not run.
  """
  @spec answer(t(), Lifecycle.result(), Lifecycle.results(), [term()]) ::
          :ran | {:not_run, String.t()} | {:not_reached, String.t()}
  def answer(%__MODULE__{check: check, at: at} = request, walk, results, events) do
    cond do
      fix_runs?(events, at) -> :ran
      match?(%{check: ^check, again: ^at}, walk) -> {:not_run, nothing_to_run(check)}
      ran?(request, results, wanted(walk)) -> :ran
      true -> {:not_reached, not_reached(check, walk)}
    end
  end

  # The result of a Check that ran again that runs the request: a pass; any result once the walk is done, as a merged
  # Card runs Shipped (conductor#514).
  defp wanted(%{stage: :done}), do: :any
  defp wanted(_walk), do: :pass

  # True when the CheckRanAgain Event of the request holds a Command.
  defp fix_runs?(events, at),
    do: Enum.any?(events, &match?(%CheckRanAgain{again: ^at, commands: [_ | _]}, &1))

  # True when the walk ran the Check of the request again, with the result `result`, or with any result for `:any`.
  defp ran?(%__MODULE__{check: check, at: at}, results, result) do
    case results do
      %{^check => %{fingerprint: fingerprint, result: ran}} when result in [ran, :any] ->
        String.ends_with?(fingerprint, Fingerprinter.again("", at))

      _none ->
        false
    end
  end

  defp nothing_to_run(check) do
    case check.fix() do
      nil ->
        "#{name(check)} gives Fail again, and it has no fix Command: it waits on its Facts"

      fix ->
        "#{name(check)} gives Fail again, but its fix #{fix} has nothing new to run on these Facts"
    end
  end

  defp not_reached(check, %{check: stop}),
    do:
      "the walk stops at #{name(stop)} first, so #{name(check)} does not run, and Conductor keeps no request"

  defp not_reached(check, _done),
    do:
      "the walk stops at no Check, so #{name(check)} does not run, and Conductor keeps no request"

  @doc """
  The name of `check`, as a request names it: the last part of its module name. The fix job of a request keeps it, so
  a restart rebuilds the request (`Conductor.Core.Events.CheckRanAgain`, conductor#545).

      iex> Conductor.Core.Facts.RunAgain.name(Conductor.Core.Lifecycle.Checks.CodeReviewPassed)
      "CodeReviewPassed"
  """
  @spec name(module()) :: String.t()
  def name(check), do: check |> Module.split() |> List.last()

  @doc "The name of each Check that a request can name, in the order of the alphabet."
  @spec names() :: [String.t()]
  def names, do: named() |> Enum.map(&elem(&1, 0)) |> Enum.sort()

  # Each Check with its name: the last part of its module name.
  defp named,
    do: for(check <- Lifecycle.checks(), do: {name(check), check})
end
