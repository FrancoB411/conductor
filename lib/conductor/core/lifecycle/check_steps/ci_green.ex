defmodule Conductor.Core.Lifecycle.CheckSteps.CIGreen do
  @moduledoc """
  Passes when CI passed on the Card's pull request. CIEnded comes before it, so it fails only when CI ended red. Its fix
  Command tells the Card's Engineer that CI ended red on the newest commit (`:tell_engineer`, conductor#66).
  """

  @behaviour Conductor.Core.Lifecycle.CheckStep

  @impl true
  def check(%{pull_request: %{ci: "success"}}), do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: :tell_engineer
end
