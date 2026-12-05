defmodule Conductor.Architecture.TermParityTest do
  @moduledoc """
  Fails when a Check or a Command of Conductor is not a term of the ubiquitous language (conductor#54, from
  conductor#209). The failure names the module and the missing term.
  """

  use ExUnit.Case, async: true

  alias Conductor.TermParity

  test "each Check and Command of the app is a term of the ubiquitous language" do
    names = TermParity.names()
    assert {Conductor.Core.Lifecycle.Checks.CIGreen, "CIGreen"} in names
    assert {Conductor.Commands.PostChecks, "PostChecks"} in names
    assert TermParity.check(File.read!(TermParity.guide())) == :ok
  end

  test "a Check or Command with no term fails, and the message names the module and the term" do
    text = "- **CIGreen** (Thing): Passes when CI passed.\n"

    assert {:error, message} =
             TermParity.check(text, [
               {Conductor.Core.Lifecycle.Checks.CIGreen, "CIGreen"},
               {Conductor.Commands.PostChecks, "PostChecks"}
             ])

    assert message =~ "Conductor.Commands.PostChecks: PostChecks"
    assert message =~ TermParity.guide()
    refute message =~ "Checks.CIGreen"
  end
end
