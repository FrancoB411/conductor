defmodule Conductor.Core.Events.InputChangedTest do
  @moduledoc "InputChanged names each change of an approved input once (lib/conductor/core/events/input_changed.ex)."

  use ExUnit.Case, async: true

  alias Conductor.Core.Events.InputChanged
  alias Conductor.Core.Facts.Card
  alias Conductor.Test.CardText

  test "a Story change of a Card with no pull request has a key with the edit time and no commit" do
    approved = %Card{card: "c#1", body: CardText.valid()}
    story = "Feature: Another\n  Scenario: It runs\n    Given a Card\n"

    changed = %Card{
      approved
      | body: CardText.valid(story: story),
        updated_at: "2026-12-05T10:00:00Z"
    }

    saved = %{card: approved, approved: approved, column: "Build"}
    facts = %{saved | card: changed}

    assert [%InputChanged{card: "c#1", key: key}] = InputChanged.of("c#1", saved, facts)
    assert String.ends_with?(key, "@2026-12-05T10:00:00Z/")
  end
end
