defmodule Conductor.Core.Lifecycle.Checks.RequiredChecksReported do
  @moduledoc """
  Passes when every check that master requires reported a status on the newest commit of the Card's pull request
  (conductor#122): the Card's `:required_checks` Fact is of that commit, and each of its required checks is among the
  reported ones. The required checks are the jobs of the repo's CI files on master that run on this pull request
  (`Conductor.Core.Facts.RequiredChecks`): a job whose `paths:` or `paths-ignore:` filter leaves out every file that the
  pull request changes never starts, so it is not required (conductor#449). It comes before CIEnded, so a check that
  never started cannot hide behind the green result of the others.

  No Command fixes it: it gives Wait, never Fail, and Conductor waits on CI (conductor#470). Past the time "No CI
  started after", the Card's `ci-running` Stop names each check with no status (`Conductor.Core.Stops`). A merged pull
  request passes it, and so does a branch behind master (conductor#516): the required checks come from master's CI
  files, so a job that master added after the branch's base never runs on the branch, and only MasterCurrent's update
  ends that wait. CIEnded and CIGreen still read the branch's own CI before the update.

  It fails closed (conductor#408): an open pull request with no `:required_checks` Fact, or with a Fact of no commit,
  does not pass it (Wait), so a row saved before conductor#122 never skips the required checks before the merge. The
  GitHost Sensor gives the Fact with each read of an open pull request, so its next read ends that wait. A Card with no open pull
  request and no Fact passes it: `PullRequestOpen` stops the walk then.
  """

  @behaviour Conductor.Core.Lifecycle.CheckTemplate

  # The required checks, those that reported, and the newest commit of the pull request.
  @impl true
  def facts, do: [:required_checks, :pull_request]

  @impl true
  def check(%{pull_request: %{merged: true}}), do: :pass

  # A branch behind master passes (conductor#516): master's CI files may name a job that the branch does not run yet,
  # so the walk goes on to MasterCurrent, whose update gives a commit that runs it. It still needs the Fact of the head.
  def check(%{required_checks: %{commit: head} = checks, pull_request: %{head: head} = pull})
      when is_binary(head),
      do: if(checks.required -- checks.reported == [] or behind?(pull), do: :pass, else: :wait)

  def check(%{required_checks: _checks}), do: :wait

  def check(%{pull_request: %{number: number}}) when is_integer(number), do: :wait

  def check(_facts), do: :pass

  defp behind?(%{behind: behind}), do: is_binary(behind)
  defp behind?(_pull_request), do: false

  @impl true
  def fix, do: nil

  # It only reads Facts.
  @impl true
  def outside_work?, do: false
end
