defmodule Conductor.Inputs.OutputScanTest do
  # dendral/conductor#310: the Stop scan reads the file of each item of a TechLead's Checked line through the GitHost.
  # A file that the GitHost does not give, because it fails, raises or does not answer in time, is not read, and its
  # items pass: the scan never blames the TechLead for a GitHost that does not answer.
  # Not async: the tests name the GitHost Adapter in the app's config.
  use ExUnit.Case, async: false
  use Mimic

  alias Conductor.Adapters.GitHost.Fake
  alias Conductor.BoardActions
  alias Conductor.Inputs.OutputScan
  alias Conductor.Scope

  @reply ~s(I propose a fix: one list of rules.\n\nChecked: conductor/lib/x.ex:2 "defp x")

  setup do
    start_supervised!(Fake)
    BoardActions.use_git_host(Fake)
    {:ok, scope: Scope.for_account(Scope.tech_lead_account(), :tech_lead)}
  end

  test "a file that the GitHost fails to give is not read, and its item passes", %{scope: scope} do
    Fake.fail_files(:timeout)
    assert OutputScan.stop(scope, @reply) == nil
  end

  test "a file whose read raises is not read, and its item passes", %{scope: scope} do
    stub(Fake, :file, fn _repo, _branch, _path -> raise "Gitea does not answer" end)
    assert OutputScan.stop(scope, @reply) == nil
  end

  test "a file that the GitHost does not give in time is not read, and its item passes", %{
    scope: scope
  } do
    stub(Fake, :file, fn _repo, _branch, _path -> Process.sleep(:infinity) end)
    assert OutputScan.stop(scope, @reply) == nil
  end

  test "a file of no repo fails its item", %{scope: scope} do
    assert OutputScan.stop(scope, @reply).reason =~ "is not a line of a file of a repo"
  end
end
