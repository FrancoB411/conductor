defmodule Conductor.Core.Lifecycle.Checks.SpecValid do
  @moduledoc """
  Passes when the Card's text breaks no syntactic rule of `Conductor.Core.CardSpec`: its required sections and a
  well-formed Story (guides/architecture/validation-and-review.md, section 2; conductor#199). It reads the rules that
  the text breaks from the Card's `:spec` Fact, which `Conductor.Core.Facts` puts with each `Card` Fact, so it calls
  no module (guides/architecture/boundary.md, rule 13). A Card that fails stays in Draft, so no Engineer starts, and
  its `spec-invalid` Stop names each broken rule on the TechLead's to-do list (`Conductor.Core.Stops`). No Command
  fixes it: the TechLead fixes the Card's text, and the next walk passes it.

  It reads the Card's newest text, so a Card whose text breaks after the move stops too. With no `:spec` Fact yet, it
  fails: Conductor never starts an Engineer on a Card whose text it has not read. A merged pull request passes it: the
  merge ends the Card, and the walk then runs no later Check (`Conductor.Core.Lifecycle`).
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The rules that the Card's text breaks, and the merge of its pull request.
  @impl true
  def facts, do: [:spec, :pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass
  def check(%{spec: []}), do: :pass
  def check(_facts), do: :fail

  @impl true
  def fix, do: nil

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
