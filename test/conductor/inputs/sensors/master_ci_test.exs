defmodule Conductor.Inputs.Sensors.MasterCITest do
  @moduledoc """
  The MasterCI Sensor sends the newest commits of master of each repo to the StateKeeper (conductor#777). It drives the
  Gitea twin.
  """

  # Not async: the test changes the app's config, and the StateKeeper is a named process.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Conductor.Adapters.GitHost.Gitea
  alias Conductor.Adapters.GitHost.Gitea.Twin
  alias Conductor.BoardActions
  alias Conductor.Core.Facts.MasterCI
  alias Conductor.Inputs.SensorRuns
  alias Conductor.Runtime.StateKeeper

  setup do
    Twin.new_org()
    BoardActions.use_git_host(Gitea)
    repo = "early-#{System.unique_integer([:positive])}"
    old = Application.fetch_env!(:conductor, :merge_without_second_ci)
    Application.put_env(:conductor, :merge_without_second_ci, [repo])

    on_exit(fn ->
      Application.put_env(:conductor, :merge_without_second_ci, old)

      for name <- [repo, "conductor"],
          do: StateKeeper.update(%MasterCI{repo: name, master_commits: []})
    end)

    for name <- [repo, "conductor"] do
      Twin.add_card(name)
      Twin.ci_on_master(name)
      Twin.master_ci(name, "test", "success")
    end

    {:ok, %{repo: repo}}
  end

  test "sends the commits of Conductor's own repo and of each repo with the setting", %{
    repo: repo
  } do
    assert SensorRuns.of(:master_ci).() == :ok

    for name <- [repo, "conductor"],
        do: assert([%{sha: "master-0", ci: "success"}] = StateKeeper.master_commits(name))
  end

  test "a failed read of one repo sends no Fact of it, and the other repo still gets its Fact", %{
    repo: repo
  } do
    Twin.fail_repo(repo, :commits, 500)

    log =
      capture_log(fn ->
        assert {:shutdown, "Gitea answered 500: " <> _} = catch_exit(SensorRuns.of(:master_ci).())
      end)

    assert log =~ "The MasterCI Sensor could not read master of #{repo}"
    assert StateKeeper.master_commits(repo) == []
    assert [%{ci: "success"}] = StateKeeper.master_commits("conductor")
  end
end
