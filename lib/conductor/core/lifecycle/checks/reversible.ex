defmodule Conductor.Core.Lifecycle.Checks.Reversible do
  @moduledoc """
  Passes when the Card never had the Irreversible label, when the Owner granted its merge, or when its pull request is
  merged (conductor#84, conductor#652). The Owner's move into Build approved the merge of a reversible Card, so Conductor
  merges it. An Irreversible Card waits on the Owner's grant line "merge <repo>#<n>": the TechLead spends the grant,
  and Conductor writes the merge approval on the Card (`Conductor.Core.Approval`). No Command fixes the wait, so it
  gives Wait, never Fail (conductor#470).

  The walk runs it right before MasterCurrent (`Conductor.Core.Lifecycle.Transitions.BuildToReview`): a Card that
  waits here holds no turn of the merge queue, so Conductor never updates its branch while it waits on the Owner.

  Once Irreversible, the Owner approves the merge (conductor#759): the `:irreversible` Fact stays true when an account
  takes the label off (`Conductor.Core.Approval.irreversible?/1`).

  It also reads the Card's newest label, so a Card that becomes Irreversible after the move waits too. With no `:card`
  Fact yet, it gives Wait: Conductor never merges a Card whose label it has not read. It reads the label by its full
  scoped name only, `change/irreversible`, which the org and conductor both hold (`Conductor.Core.Facts.Card`;
  conductor#216). A Check calls no module (boundary.md, rule 13), so it names the label here.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The Card's labels, whether it ever had the Irreversible label, the Owner's approval with its grant of the merge, and
  # the merge of its pull request.
  @impl true
  def facts, do: [:card, :irreversible, :approved, :pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass
  def check(%{approved: %{merge: true}}), do: :pass
  def check(%{irreversible: true}), do: :wait

  def check(%{card: %{labels: labels}}),
    do: if("change/irreversible" in labels, do: :wait, else: :pass)

  def check(_facts), do: :wait

  @impl true
  def fix, do: nil

  # An Irreversible Card waits on the Owner's grant of its merge.
  @impl true
  def outside_work?, do: true
end
