defmodule Conductor.Features.Conductor213Test do
  # dendral/conductor#213: the TechLead gets one item on its to-do list for each failed Deploy, with the commit, the
  # failed step and the end of the build log. Each scenario has its own Deploy home in a temporary folder
  # (test/support/deploy_world.ex), as the tests of conductor#40 do: the real Lock, Check and Standby of Blue run in this
  # VM, and the stand-in copy of config/test.exs fails its smoke test when the commit holds the file SMOKE_FAILS. The
  # TechLead reads the to-do Query through the real Endpoint.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the tests change the Deploy config, and start the named Lock and Check.
  use Cabbage.Feature, async: false, file: "conductor-213.feature"

  import Conductor.Test.APIRequests, only: [as: 3]
  import Phoenix.ConnTest

  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Check
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    tmp = Path.join(System.tmp_dir!(), "conductor-213-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    {:ok, %{tmp: tmp, conn: build_conn()}}
  end

  # Blue holds the lock at commit A and runs the check of Deploy; its stop tells the test.
  defp start_blue(tmp) do
    world = DeployWorld.home(tmp)
    test = self()
    DeployWorld.configure(world, "blue")
    start_supervised!(Deploy.Supervisor.child_spec(work: [], stop: &send(test, {:stopped, &1})))
    DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "Blue holds no lock")
    world
  end

  defp fails(world, b) do
    failed = Path.join(world.home, "deploy-failed")
    DeployWorld.eventually(fn -> File.exists?(failed) end, "no Deploy failed")
    {:ok, %{world: world, b: b}}
  end

  # The items of the TechLead's to-do list for a failed Deploy.
  defp deploy_items(conn) do
    tech_lead = as(conn, LinuxUserHeader.conductor(), Tokens.tech_lead())

    assert %{"role" => "tech_lead", "items" => items} =
             json_response(get(tech_lead, "/api/queries/to_do"), 200)

    for %{"cause" => "deploy-failed"} = item <- items, do: item
  end

  # Scenario: The smoke test fails

  defgiven ~r/^a new commit on master\z/, _, %{tmp: tmp} do
    world = start_blue(tmp)
    {:ok, %{world: world}}
  end

  defwhen ~r/^its Deploy fails at the smoke test\z/, _, %{world: world} do
    fails(world, DeployWorld.commit(world, "SMOKE_FAILS"))
  end

  defthen ~r/^the TechLead's to-do list holds one item with the commit, the step and the log tail\z/,
          _,
          %{conn: conn, b: b} do
    # The Deploy writes deploy-failed before the StateKeeper writes the item, so the step waits for the item.
    DeployWorld.eventually(fn -> deploy_items(conn) != [] end, "no item for the failed Deploy")
    assert [item] = deploy_items(conn)
    assert %{"commit" => ^b, "step" => "smoke test", "card" => nil} = item
    assert item["error"] =~ "the smoke test failed: its web page: the page answered HTTP 500"
    # The end of the build log of Green: the stand-in copy's own output, with its secret redacted.
    assert item["log_tail"] =~ "the stand-in copy fails its smoke test"
    assert item["log_tail"] =~ "Authorization: Bearer [REDACTED]"
    refute item["log_tail"] =~ "s3cr3t"
    :ok
  end

  # Scenario: The same commit gives one message

  defgiven ~r/^a commit in deploy-failed\z/, _, %{tmp: tmp} do
    world = start_blue(tmp)
    {:ok, context} = fails(world, DeployWorld.commit(world, "SMOKE_FAILS"))

    DeployWorld.eventually(
      fn -> deploy_items(build_conn()) != [] end,
      "no item for the failed Deploy"
    )

    {:ok, context}
  end

  defwhen ~r/^the working copy reads master again at that commit\z/, _, _context do
    # Two more checks of master: each skips the failed commit, and hands the same failed Deploy to the StateKeeper.
    assert Check.check() == :skip
    assert Check.check() == :skip
    :ok
  end

  defthen ~r/^no second item shows\z/, _, %{conn: conn, b: b} do
    assert [%{"commit" => ^b}] = deploy_items(conn)
    :ok
  end
end
