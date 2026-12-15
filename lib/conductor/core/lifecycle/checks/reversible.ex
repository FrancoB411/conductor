defmodule Conductor.Core.Lifecycle.Checks.Reversible do
  @moduledoc """
  Passes when the Card has no Irreversible label, or when its pull request is merged (conductor#84). The Owner's move
  into Build approved the merge of a reversible Card, so Conductor merges it. An Irreversible Card waits on the
  Owner's merge: no Command fixes it, so it gives Wait, never Fail (conductor#470), and the Owner's merge passes it.

  It reads the Card's newest label, so a Card that becomes Irreversible after the move waits too. With no `:card`
  Fact yet, it gives Wait: Conductor never merges a Card whose label it has not read. It reads the label by its full
  scoped name only, `change/irreversible`, which the org and conductor both hold (`Conductor.Core.Facts.Card`;
  conductor#216). A Check calls no module (boundary.md, rule 13), so it names the label here.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The Card's labels, and the merge of its pull request.
  @impl true
  def facts, do: [:card, :pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass

  def check(%{card: %{labels: labels}}),
    do: if("change/irreversible" in labels, do: :wait, else: :pass)

  def check(_facts), do: :wait

  @impl true
  def fix, do: nil

  # An Irreversible Card waits on the Owner's merge.
  @impl true
  def outside_work?, do: true
end
