defmodule Conductor.Architecture.TransitionParityTest do
  @moduledoc """
  Fails when a Transition names a Check that is no module of lib/conductor/core/lifecycle/checks/ (conductor#209;
  guides/architecture/ui-and-operations.md, section 5). The failure names the Transition and the Check.
  """

  use ExUnit.Case, async: true

  alias Conductor.Core.Lifecycle.Transitions.BuildToReview
  alias Conductor.TransitionParity

  test "each Transition of the app names only Check modules that exist" do
    assert BuildToReview in TransitionParity.transitions()
    assert TransitionParity.check() == :ok
  end
end
