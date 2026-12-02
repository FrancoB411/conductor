defmodule Conductor.Architecture.FingerprintListsTest do
  @moduledoc """
  Fails when a CheckStep of lib/ names no Facts, or reads a Fact it does not name (guides/architecture/modules.md,
  "fingerprint lists"; conductor#71). The failure names the module.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Lifecycle.CheckSteps.CIGreen
  alias Conductor.FingerprintLists

  test "each CheckStep of lib/ names every Fact it reads" do
    assert FingerprintLists.check_steps() != []
    assert FingerprintLists.check(FingerprintLists.check_steps()) == :ok
  end

  test "check/1 names a CheckStep that names no Facts" do
    assert {:error, message} = FingerprintLists.check([CIGreen, Conductor.UnnamedCheckStep])
    assert message =~ "name no Facts they read"
    assert message =~ "Conductor.UnnamedCheckStep"
    refute message =~ "CIGreen"
  end

  test "check/2 names a CheckStep that reads a Fact it does not name" do
    assert FingerprintLists.check([Conductor.CardTextCheckStep], [
             %{card_text: "x", column: "Build"}
           ]) == :ok

    assert {:error, message} =
             FingerprintLists.check([Conductor.MisnamedCheckStep], [
               %{card_text: "x", column: "Build"}
             ])

    assert message =~ "read a Fact they do not name"
    assert message =~ "Conductor.MisnamedCheckStep"
  end
end
