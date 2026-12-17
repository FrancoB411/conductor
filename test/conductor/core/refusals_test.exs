defmodule Conductor.Core.RefusalsTest do
  # conductor#222: the Card's line of a refused call, and the text of its Wait.
  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.Refusal
  alias Conductor.Core.Refusals

  doctest Refusals

  @refusal %Refusal{
    card: "c#1",
    tool: "Bash",
    command: "npm install left-pad@1.3.0",
    description: "pad",
    reason: "[R]"
  }

  test "of two lines that name the call, the one with more of its words is the Card's line" do
    body = "- Use `left-pad` for the report.\n- Install `left-pad@1.3.0` with npm.\n"

    assert Refusals.named(@refusal, body).line == "- Install `left-pad@1.3.0` with npm."
  end
end
