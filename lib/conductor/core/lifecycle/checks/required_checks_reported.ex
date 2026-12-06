defmodule Conductor.Core.Lifecycle.Checks.RequiredChecksReported do
  @moduledoc """
  Passes when every check that master requires reported a status on the newest commit of the Card's pull request
  (conductor#122): the Card's `:required_checks` Fact is of that commit, and each of its required checks is among the
  reported ones. The required checks are the jobs of the repo's CI files on master that run on a pull request
  (`Conductor.Core.Facts.RequiredChecks`). It comes before CIEnded, so a check that never started cannot hide behind
  the green result of the others.

  No Command fixes it: Conductor waits on CI. Past the time "No CI started after", the Card's `ci-running` Stop names
  each check with no status (`Conductor.Core.Stops`). A merged pull request passes it, and so does a Card with no
  `:required_checks` Fact (a row saved before conductor#122, or a Card with no open pull request).
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The required checks, those that reported, and the newest commit of the pull request.
  @impl true
  def facts, do: [:required_checks, :pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass

  def check(%{required_checks: %{commit: commit} = checks, pull_request: %{head: head}}) do
    if commit == head and checks.required -- checks.reported == [], do: :pass, else: :fail
  end

  def check(_facts), do: :pass

  @impl true
  def fix, do: nil

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
