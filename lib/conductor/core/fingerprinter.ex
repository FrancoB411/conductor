defmodule Conductor.Core.Fingerprinter do
  @moduledoc """
  Makes the fingerprint of a Check from every Fact it reads (guides/architecture/modules.md, section 5, item 5).
  The Check names those Facts in `facts/0`. The Fingerprinter writes the Check and each named Fact, by name and
  value, as one canonical JSON array: map keys sorted, CRLF line ends changed to LF, and the spaces at the end of each
  line removed. It hashes the bytes with SHA-256, and gives `v1:<hex>`.

  The same Facts always give the same fingerprint, and a change of any named Fact gives a new one. A Fact the Check
  does not name never changes it. `Lifecycle.walk/3` compares the fingerprints, and the StateKeeper keeps the saved
  results.

  It also makes the fingerprint of each fix Command from the Command's name and its input params (`key/2`,
  conductor#574), so ObanUniqueJob runs the fix once for each input.
  """

  @again ":again-"

  @doc "The fingerprint, `v1:<hex>`, of the Facts in `facts` that `check` names."
  @spec fingerprint(module(), map()) :: String.t()
  def fingerprint(check, facts),
    do:
      hash([
        inspect(check)
        | Enum.map(check.facts(), &[Atom.to_string(&1), Map.get(facts, &1)])
      ])

  @doc """
  `fingerprint` for a request at `at` to run a Check again (conductor#204): `fingerprint` with `:again-<at>` added.
  The walk saves the Check's result under it, and ObanUniqueJob keys the Check's fix with it, so the fix runs once
  more.
  """
  @spec again(String.t(), String.t()) :: String.t()
  def again(fingerprint, at), do: fingerprint <> @again <> at

  @doc """
  The fingerprint of `command`, a picked Command, whose input is the params `inputs` (conductor#574). A fix Command
  (`fix: true`) gets the hash of its name and of those params, so it runs once for each input, and no input is left out
  of its key. Each other param is context, so a change of it gives the same key. A request to run its Check again
  (`again`) adds `:again-<at>`, so the fix runs once more. Each other Command keeps the fingerprint it carries.

      iex> Conductor.Core.Fingerprinter.key(%{command: :move_card, card: "c#1", fingerprint: "c#1:build"}, [])
      "c#1:build"
  """
  @spec key(%{required(:fingerprint) => String.t(), optional(atom()) => term()}, [atom()]) ::
          String.t()
  def key(%{fix: true, command: name} = command, inputs) do
    key = hash([name, Map.take(command, inputs)])

    case command do
      %{again: at} when is_binary(at) -> again(key, at)
      _plain -> key
    end
  end

  def key(%{fingerprint: fingerprint}, _inputs), do: fingerprint

  @doc """
  The fingerprint, `v1:<hex>`, of `value` written as canonical JSON, as for a Check: the CommandPicker's redraw of
  the roadmap graph keys its Command with it (conductor#73), and `key/2` each fix Command (conductor#574).
  """
  @spec hash(term()) :: String.t()
  def hash(value) do
    json = Jason.encode!(canonical(value))
    "v1:" <> Base.encode16(:crypto.hash(:sha256, json), case: :lower)
  end

  # A date or a time (Date, Time, NaiveDateTime, DateTime: each has a calendar) holds a tuple, which JSON cannot hold,
  # so the Fingerprinter writes it as its text.
  defp canonical(%_{calendar: _} = value), do: to_string(value)

  defp canonical(%_{} = struct), do: struct |> Map.from_struct() |> canonical()

  defp canonical(map) when is_map(map),
    do:
      map
      |> Enum.map(fn {key, value} -> {to_string(key), canonical(value)} end)
      |> Enum.sort()
      |> Jason.OrderedObject.new()

  defp canonical(list) when is_list(list), do: Enum.map(list, &canonical/1)

  defp canonical(text) when is_binary(text),
    do: text |> String.replace("\r\n", "\n") |> String.replace(~r/ +$/m, "")

  defp canonical(value), do: value
end
