defmodule Conductor.Architecture.FingerprintListsTest do
  @moduledoc """
  Fails when a Check of lib/ names no Facts, or reads a Fact it does not name (guides/architecture/modules.md,
  "fingerprint lists"; conductor#71). The failure names the module.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Lifecycle.Checks.CIGreen
  alias Conductor.FingerprintLists

  test "each Check of lib/ names every Fact it reads" do
    assert FingerprintLists.checks() != []
    assert FingerprintLists.check(FingerprintLists.checks()) == :ok
  end

  test "check/1 names a Check that names no Facts" do
    assert {:error, message} = FingerprintLists.check([CIGreen, Conductor.UnnamedCheck])
    assert message =~ "name no Facts they read"
    assert message =~ "Conductor.UnnamedCheck"
    refute message =~ "CIGreen"
  end

  test "check/2 names a Check that reads a Fact it does not name" do
    assert FingerprintLists.check([Conductor.CardTextCheck], [
             %{card_text: "x", column: "Build"}
           ]) == :ok

    assert {:error, message} =
             FingerprintLists.check([Conductor.MisnamedCheck], [
               %{card_text: "x", column: "Build"}
             ])

    assert message =~ "read a Fact they do not name"
    assert message =~ "Conductor.MisnamedCheck"
  end
end
