defmodule Conductor.Laws.CommandPickerTest do
  @moduledoc """
  The laws job of CI (conductor#64): Lean checks the proof of each law of the CommandPicker, for every Event. The
  default `mix test` leaves these tests out; `MIX_ENV=laws mix test --only laws` runs them, in `nix develop`, where Elan
  is.
  """

  use ExUnit.Case, async: true

  alias Conductor.Laws

  @moduletag :laws
  # Lean takes about 15 seconds for the laws, and longer with no cache.
  @moduletag timeout: 600_000

  test "Lean checks the proof of each law of the CommandPicker" do
    assert Laws.verify() == :ok
  end

  # Unit: a copy of the CommandPicker whose move always carries the Draft column, not the column of its Stage.
  test "a copy of the CommandPicker that breaks one law fails that law only" do
    assert {:error, failed} =
             Laws.verify_broken("column: column_of(stage)", "column: column_of(:draft)")

    assert Map.keys(failed) == [:move_carries_its_column]
  end
end
