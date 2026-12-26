defmodule Conductor.Features.Conductor783Test do
  # dendral/conductor#783: Conductor tries a commit again when only the time of its Deploy ran out, and never tries a
  # broken commit again. Each scenario has its own Deploy home in a temporary folder (test/support/deploy_world.ex), as
  # the tests of conductor#40 do: the real Lock, Check and Standby of Blue run in this VM. The stand-in build waits for
  # the file <home>/go when the commit holds BUILD_WAITS, and fails when it holds BUILD_FAILS. No test waits 10 minutes:
  # it moves the time of the StateKeeper 10 minutes on with a Clock Fact.
  # Step patterns end with \z, never a dollar sign: Gitea's fill changes every dollar sign in test/**.
  # Not async: the tests change the Deploy config, and start the named Lock and Check.
  use Cabbage.Feature, async: false, file: "conductor-783.feature"

  import Conductor.Test.APIRequests, only: [as: 3, clock_fact: 0]
  import Phoenix.ConnTest

  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Check
  alias Conductor.Runtime.Deploy.Decision
  alias Conductor.Test.LinuxUserHeader
  alias Conductor.Tokens

  @endpoint ConductorWeb.Endpoint

  setup tags do
    Conductor.DataCase.setup_sandbox(tags)
    clock_fact()
    tmp = Path.join(System.tmp_dir!(), "conductor-783-#{System.unique_integer([:positive])}")
    File.mkdir_p!(tmp)
    on_exit(fn -> File.rm_rf!(tmp) end)
    {:ok, %{tmp: tmp}}
  end

  # Blue holds the lock at commit A and runs the check of Deploy; its stop tells the test. A build has 3 s: the
  # deadline counts whole seconds, and the checkout needs a part of them on a slow CI runner.
  defp start_blue(tmp) do
    world = DeployWorld.home(tmp)
    test = self()
    DeployWorld.configure(world, "blue", build_secs: 3)
    start_supervised!(Deploy.Supervisor.child_spec(work: [], stop: &send(test, {:stopped, &1})))
    DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "Blue holds no lock")
    world
  end

  defp read_failed(world) do
    case File.read(Path.join(world.home, "deploy-failed")) do
      {:ok, text} -> Decision.read_failed(text)
      {:error, :enoent} -> nil
    end
  end

  # Waits until the try `n` of a commit failed.
  defp failed_try(world, n) do
    DeployWorld.eventually(
      fn -> match?(%{tries: ^n}, read_failed(world)) end,
      "no failed try #{n}"
    )

    read_failed(world)
  end

  # The items of the TechLead's to-do list for a failed Deploy.
  defp deploy_items do
    tech_lead = as(build_conn(), LinuxUserHeader.conductor(), Tokens.tech_lead())
    %{"items" => items} = json_response(get(tech_lead, "/api/queries/to_do"), 200)
    for %{"cause" => "deploy-failed"} = item <- items, do: item
  end

  # Scenario: The build runs out of time

  defgiven ~r/^a build that passed its time limit\z/, _, %{tmp: tmp} do
    world = start_blue(tmp)
    b = DeployWorld.commit(world, "BUILD_WAITS")
    assert %{commit: ^b, step: "build", kind: :out_of_time} = failed_try(world, 1)

    # Before the 10 minutes pass, Conductor waits, and the TechLead has nothing to do.
    assert Check.check() == :skip
    assert deploy_items() == []
    {:ok, %{world: world, b: b}}
  end

  defwhen ~r/^10 minutes have passed and no newer commit is on master\z/, _, %{world: world} do
    # The machine is calm again: the build ends at once, and has time.
    DeployWorld.configure(world, "blue", build_secs: 240)
    File.write!(Path.join(world.home, "go"), "")
    DeployWorld.pass_ten_minutes()
    :ok
  end

  defthen ~r/^Conductor builds the same commit again\z/, _, %{world: world, b: b} do
    # The second build passes, so the version goes live with no act of a person.
    DeployWorld.eventually(
      fn -> DeployWorld.lock_line(world) == "green #{b}" end,
      "the commit did not go live"
    )

    assert_receive {:stopped, 0}, 10_000
    assert read_failed(world) == nil
    :ok
  end

  # Scenario: The third try runs out of time

  defgiven ~r/^the same commit ran out of time three times\z/, _, %{tmp: tmp} do
    world = start_blue(tmp)
    b = DeployWorld.commit(world, "BUILD_WAITS")

    for n <- 1..2 do
      assert %{commit: ^b, kind: :out_of_time} = failed_try(world, n)
      assert deploy_items() == []
      DeployWorld.pass_ten_minutes()
    end

    assert %{commit: ^b, kind: :out_of_time} = failed_try(world, 3)
    {:ok, %{world: world, b: b, tries: 3}}
  end

  defthen ~r/^the TechLead's to-do list names the commit, the step and the load\z/, _, %{b: b} do
    DeployWorld.eventually(fn -> deploy_items() != [] end, "no item for the failed Deploy")
    assert [%{"commit" => ^b, "step" => "build", "error" => error}] = deploy_items()

    assert error =~
             ~r/the build took longer than 3 s .*; the load of the workstation was [\d.]+\z/

    :ok
  end

  # Scenario: The code is broken

  defgiven ~r/^a build that ended with a compile error\z/, _, %{tmp: tmp} do
    world = start_blue(tmp)
    b = DeployWorld.commit(world, "BUILD_FAILS")
    assert %{commit: ^b, step: "build", kind: :failed} = failed_try(world, 1)
    {:ok, %{world: world, b: b, tries: 1}}
  end

  # Steps of both scenarios with no next try

  defwhen ~r/^Conductor looks at master again\z/, _, _context do
    DeployWorld.pass_ten_minutes()
    {:ok, %{decision: Check.check()}}
  end

  defthen ~r/^it does not try that commit again\z/, _, %{world: world, tries: tries} = context do
    assert context.decision == :skip
    assert Check.check() == :skip
    assert %{job: nil} = :sys.get_state(Check)
    assert read_failed(world).tries == tries
    :ok
  end
end
