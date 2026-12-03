defmodule Conductor.Core.Lifecycle.CheckSteps.Reversible do
  @moduledoc """
  Passes when the Card has no `Irreversible` label, or when its pull request is merged (conductor#84). The Owner's move
  into Build approved the merge of a reversible Card, so Conductor merges it. An Irreversible Card waits on the
  Owner's merge: no Command fixes it, so Conductor waits, and the Owner's merge passes it.

  It reads the Card's newest label, so a Card that becomes Irreversible after the move waits too. With no `:card`
  Fact yet, it fails: Conductor never merges a Card whose label it has not read. It matches the label in any case:
  conductor has `Irreversible`, and the org has `irreversible`. A CheckStep calls no module (boundary.md, rule 13), so
  it checks the label here.
  """

  @behaviour Conductor.Core.Lifecycle.CheckStep

  # The Card's labels, and the merge of its pull request.
  @impl true
  def facts, do: [:card, :pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass

  def check(%{card: %{labels: labels}}),
    do: if(Enum.any?(labels, &(String.downcase(&1) == "irreversible")), do: :fail, else: :pass)

  def check(_facts), do: :fail

  @impl true
  def fix, do: nil
end
