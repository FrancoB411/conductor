defmodule Conductor.Core.RefusalsTest do
  # conductor#222: the Card's line of a refused call, the text of its Wait, and the prompt that answers it.
  use ExUnit.Case, async: true

  alias Conductor.Core.Facts.Engineer
  alias Conductor.Core.Facts.Refusal
  alias Conductor.Core.Refusals

  doctest Refusals

  @refusal %Refusal{card: "c#1", tool: "Bash", command: "npm i x", reason: "[R]", at: 100}

  test "of two lines that name the call, the one with more of its words is the Card's line" do
    body = "- Use `left-pad` for the report.\n- Install `left-pad@1.3.0` with npm.\n"

    assert Refusals.line(body, %{command: "npm install left-pad@1.3.0", description: "pad"}) ==
             "- Install `left-pad@1.3.0` with npm."
  end

  test "a prompt of the TechLead or of the Owner after the refusal answers it, and no other line does" do
    prompt = fn from, at ->
      %Engineer{
        card: "c#1",
        session: "s",
        hook: "UserPromptSubmit",
        from: from,
        at: DateTime.from_unix!(at)
      }
    end

    assert Refusals.answered?(@refusal, prompt.("tech-lead", 101))
    assert Refusals.answered?(@refusal, prompt.("owner", 101))
    refute Refusals.answered?(@refusal, prompt.("conductor", 101))
    refute Refusals.answered?(@refusal, prompt.("tech-lead", 100))
    refute Refusals.answered?(@refusal, %{prompt.("tech-lead", 101) | hook: "Stop"})
    refute Refusals.answered?(@refusal, nil)
  end
end
