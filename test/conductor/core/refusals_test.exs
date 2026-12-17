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

  # conductor#492: the newest prompt of the TechLead or of the Owner answers the refusal whatever hook came after it,
  # and so does a tell_engineer that is done. The answer is the first such time after the refusal.
  test "a prompt of the TechLead or of the Owner, or a tell_engineer, after the refusal answers it at its time" do
    at = &DateTime.from_unix!/1

    engineer = fn hook, prompted_at ->
      %Engineer{card: "c#1", session: "s", hook: hook, at: at.(150), prompted_at: prompted_at}
    end

    # The Engineer ended its turn after the prompt: the prompt still answers the refusal.
    assert Refusals.answer(@refusal, engineer.("Stop", at.(101)), nil) == at.(101)
    assert Refusals.answer(@refusal, engineer.("UserPromptSubmit", at.(101)), nil) == at.(101)

    # A tell_engineer that is done answers it, and the first answer after the refusal wins.
    assert Refusals.answer(@refusal, nil, at.(120)) == at.(120)
    assert Refusals.answer(@refusal, engineer.("Stop", at.(130)), at.(120)) == at.(120)
    assert Refusals.answer(@refusal, engineer.("Stop", at.(90)), at.(120)) == at.(120)

    # Zero: no prompt of a person, or one before the refusal, answers nothing.
    assert Refusals.answer(@refusal, engineer.("Stop", nil), nil) == nil
    assert Refusals.answer(@refusal, engineer.("Stop", at.(100)), at.(99)) == nil
    assert Refusals.answer(@refusal, nil, nil) == nil
  end

  # conductor#492: only a prompt of the TechLead or of the Owner sets `prompted_at`; a prompt of Conductor does not.
  test "a prompt of Conductor answers nothing" do
    prompt = fn from ->
      Conductor.Core.EngineerState.next(nil, %Conductor.Core.Facts.EngineerHook{
        session: "c#1",
        hook: "UserPromptSubmit",
        from: from,
        at: DateTime.from_unix!(101)
      })
    end

    assert Refusals.answer(@refusal, prompt.("tech-lead"), nil) == DateTime.from_unix!(101)
    assert Refusals.answer(@refusal, prompt.("owner"), nil) == DateTime.from_unix!(101)
    assert Refusals.answer(@refusal, prompt.("conductor"), nil) == nil
  end
end
