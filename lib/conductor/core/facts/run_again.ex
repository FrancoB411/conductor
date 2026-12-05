defmodule Conductor.Core.Facts.RunAgain do
  @moduledoc """
  A Fact of the Owner's or the TechLead's Command `run_check_again` (conductor#204;
  guides/architecture/card-lifecycle.md, "Run a Check again"): run the Check `check` of a Card again, asked at `at`,
  in Unix seconds from the Clock, as text. The StateKeeper keeps the newest time of each Check of the Card as the
  Card's `:run_again` Fact. The walk then drops the saved result of that Check, and the CommandPicker keys the Check's
  fix Command with the time, so ObanUniqueJob runs the fix once more.

  `new/3` finds the Check by its name in the list of `Conductor.Core.Lifecycle`, so no text of a request becomes an
  atom.
  """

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
  The fingerprint before the request at `at` was added to it, such as the commit that TellEngineer names:
  `Conductor.Core.Fingerprinter.plain/2`.
  """
  @spec plain(String.t(), String.t()) :: String.t()
  defdelegate plain(fingerprint, at), to: Fingerprinter

  @doc "The name of each Check that a request can name, in the order of the alphabet."
  @spec names() :: [String.t()]
  def names, do: named() |> Enum.map(&elem(&1, 0)) |> Enum.sort()

  # Each Check with its name: the last part of its module name.
  defp named,
    do: for(check <- Lifecycle.checks(), do: {check |> Module.split() |> List.last(), check})
end
