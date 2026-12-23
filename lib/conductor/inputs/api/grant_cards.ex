defmodule Conductor.Inputs.API.GrantCards do
  @moduledoc """
  The Cards that a bare number of the Owner's grant line can name, as in "build 446" (conductor#447, conductor#713):
  those that the StateKeeper holds, and those in Draft on the Board. After a start the StateKeeper holds no Card in
  Draft, so a line with a bare number, and no other line, reads the Draft column from Gitea
  (`Conductor.Inputs.Sensors.DraftCards`). So the number names the same Card before and after a restart, and a Card of
  another repo with the same number always counts.
  """

  alias Conductor.Authorizer
  alias Conductor.Inputs.Sensors.DraftCards
  alias Conductor.Runtime.StateKeeper

  @doc """
  The Cards that the grant line `line` can name by a bare number. When Conductor cannot read the Board, only the Cards
  that the StateKeeper holds count, and a number that none of them has gives `{:error, reason}`.
  """
  @spec of(String.t()) :: {:ok, [String.t()]} | {:error, String.t()}
  def of(line), do: cards(Authorizer.bare_numbers(line), StateKeeper.cards())

  defp cards([], held), do: {:ok, held}

  defp cards(numbers, held) do
    case DraftCards.read() do
      {:ok, draft} -> {:ok, Enum.uniq_by(draft ++ held, &String.downcase/1)}
      {:error, _reason} -> held_only(Enum.find(numbers, &(not held?(&1, held))), held)
    end
  end

  defp held?(number, held), do: Enum.any?(held, &String.ends_with?(&1, "#" <> number))

  # Conductor could not read the Board: `missing` is a number of the line that no held Card has, or nil.
  defp held_only(nil, held), do: {:ok, held}

  defp held_only(missing, _held),
    do:
      {:error,
       "Conductor could not read the Board, and holds no Card ##{missing}: " <>
         "write \"build <repo>##{missing}\", or type the line again"}
end
