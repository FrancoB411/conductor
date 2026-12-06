defmodule Conductor.Commands.StopEngineerTest do
  @moduledoc """
  The Stop Command with `label_only: true` removes only the Building label of a Card whose Engineer stopped while its
  work goes on (lib/conductor/commands/stop_engineer.ex, conductor#202). test/features/conductor_58_test.exs covers the
  end of an Engineer at the end of its Card's work.
  """

  # Not async: the test GitHost and the test Engineer are named processes.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.Commands.StopEngineer
  alias Conductor.FakeAISession
  alias Conductor.Scope

  @label_only %{card: "conductor#7", label_only: true}

  setup do
    start_supervised!(Fake)
    start_supervised!(FakeAISession)
    Fake.add_card("conductor#7")
    Fake.add_label("conductor#7", "Building")
    Fake.add_label("conductor#7", "status:backlog")
    :ok
  end

  test "label_only removes only the Building label, and a second run changes nothing more" do
    assert StopEngineer.run(Scope.system(), @label_only) == :ok
    assert Fake.labels("conductor#7") == ["status:backlog"]
    assert StopEngineer.run(Scope.system(), @label_only) == :ok
    assert Fake.labels("conductor#7") == ["status:backlog"]
  end

  test "label_only ends no Engineer and keeps the label when an Engineer runs on the Card again" do
    FakeAISession.start("conductor#7", "The first prompt.")
    assert StopEngineer.run(Scope.system(), @label_only) == :ok
    assert FakeAISession.running?("conductor#7")
    assert "Building" in Fake.labels("conductor#7")
  end

  test "an Engineer's Scope may not remove the label" do
    engineer = %Scope{account: "engineer-1", role: :engineer}
    assert StopEngineer.run(engineer, @label_only) == {:error, :unauthorized}
    assert "Building" in Fake.labels("conductor#7")
  end
end
