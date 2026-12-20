defmodule Conductor.Laws.WithCardTextTest do
  @moduledoc """
  The law of `CommandPicker.with_card_text/2` (conductor#526), as a property over Commands and Events: the function adds
  to each Command only the keys that its Command module reads, and keeps every other key of the Command as it was.

  - The start, the restart and the Fresh Start of an Engineer get `card_text`, `epic` and `feature`.
  - The code review and the search for shortcut tags get `card_text`.
  - The notice of a stale Epic test gets `epic`.
  - Each other Command stays as it was.

  Each added value is the value of the Command's own Card in the Event, or nil for a Card that the Event does not name.
  """

  use ExUnit.Case, async: true
  use ExUnitProperties

  alias Conductor.Core.CommandNames
  alias Conductor.Core.CommandPicker
  alias Conductor.LawCases

  @cards ["conductor#1", "conductor#2", "dendral#3"]
  @engineer [:start_engineer, :restart_engineer, :fresh_start]
  @text_only [:review_code, :find_shortcuts]

  #   Law: WithCardTextAddsOnlyWhatEachCommandReads
  #     Given any list of Commands and any Card texts of a BuildQueue Event
  #     When the EventBus calls with_card_text on the Commands
  #     Then each Command holds its old keys with their old values, and only the keys that its module reads
  property "a BuildQueue Event adds only the keys that each Command reads, and keeps every other key" do
    check all(commands <- list_of(command()), texts <- texts(), max_runs: LawCases.max_runs(200)) do
      result = CommandPicker.with_card_text(commands, %{card_texts: texts})

      assert length(result) == length(commands)

      for {before, after_} <- Enum.zip(commands, result),
          do: assert_adds_only_read_keys(before, after_, Map.get(texts, before.card))
    end
  end

  property "a CardChanged or StopChanged Event adds the values of its own Card, and nil to each other Card" do
    check all(
            commands <- list_of(command()),
            card <- member_of(@cards),
            values <- values(),
            max_runs: LawCases.max_runs(200)
          ) do
      event = Map.put(values, :card, card)
      result = CommandPicker.with_card_text(commands, event)

      for {before, after_} <- Enum.zip(commands, result) do
        own = if before.card == card, do: values
        assert_adds_only_read_keys(before, after_, own)
      end
    end
  end

  defp assert_adds_only_read_keys(before, after_, values) do
    values = values || %{card_text: nil, epic: nil, feature: nil}
    read = read_keys(before)

    assert Map.drop(after_, read) == Map.drop(before, read)
    assert Map.take(after_, read) == Map.take(values, read)
  end

  # The keys that the module of `command` reads from the Card text and the Epic.
  defp read_keys(%{command: name}) when name in @engineer, do: [:card_text, :epic, :feature]
  defp read_keys(%{command: name}) when name in @text_only, do: [:card_text]
  defp read_keys(%{command: :notify_engineer, input: "epic_test"}), do: [:epic]
  defp read_keys(_command), do: []

  defp command do
    gen all(
          name <- member_of(CommandNames.all()),
          card <- member_of(@cards),
          fingerprint <- string(:alphanumeric, min_length: 1),
          input <- member_of([%{}, %{input: "epic_test"}, %{input: "comment"}]),
          stale <- stale()
        ) do
      %{command: name, card: card, fingerprint: fingerprint}
      |> Map.merge(input)
      |> Map.merge(stale)
    end
  end

  # A Command may already hold old values of the keys; only a Command that reads a key gets the new value.
  defp stale do
    gen(
      all(
        values <- values(),
        keys <- member_of([[], [:card_text], [:epic], [:feature], [:card_text, :epic, :feature]])
      ),
      do: Map.take(values, keys)
    )
  end

  defp texts do
    # Each Card of @cards is named or not; a named Card has its own values.
    gen all(named <- list_of(one_of([constant(nil), values()]), length: length(@cards))) do
      for {card, values} <- Enum.zip(@cards, named), values != nil, into: %{}, do: {card, values}
    end
  end

  defp values do
    gen all(
          card_text <- one_of([constant(nil), string(:printable)]),
          epic <- one_of([constant(nil), constant("conductor#m12")]),
          feature <- one_of([constant(nil), string(:printable)])
        ) do
      %{card_text: card_text, epic: epic, feature: feature}
    end
  end
end
