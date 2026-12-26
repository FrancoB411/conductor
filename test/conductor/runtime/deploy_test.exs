defmodule Conductor.Runtime.DeployTest do
  @moduledoc """
  Deploy (lib/conductor/runtime/deploy.ex and deploy/, conductor#40): its decision, its pure parts, the work that
  starts only after the lock, and the one database of both copies.
  """

  # Not async: some tests change the Deploy config, which the named Lock and Deploy read.
  use ExUnit.Case, async: false

  alias Conductor.Adapters.Shell
  alias Conductor.DeployWorld
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Deploy.Copy
  alias Conductor.Runtime.Deploy.Decision
  alias Conductor.Runtime.Deploy.Standby
  alias Conductor.StartCommand
  alias Conductor.Tokens
  alias Config.Reader

  doctest Decision
  doctest Copy

  @moduletag :tmp_dir

  describe "decide/2" do
    test "gives idle, skip, deploy or replace for each set of inputs" do
      failed = fn commit -> %{commit: commit, kind: :failed, tries: 1, waited: 600} end

      cases = [
        {%{running: "a", failed: nil, job: nil}, "a", :idle},
        {%{running: "a", failed: failed.("a"), job: nil}, "a", :idle},
        {%{running: "a", failed: failed.("b"), job: nil}, "b", :skip},
        {%{running: "a", failed: nil, job: "b"}, "b", :skip},
        {%{running: "a", failed: failed.("b"), job: "c"}, "d", {:replace, "d"}},
        {%{running: "a", failed: nil, job: "b"}, "a", {:replace, "a"}},
        {%{running: "a", failed: failed.("c"), job: "b"}, "c", {:replace, "c"}},
        {%{running: "a", failed: failed.("b"), job: nil}, "c", {:deploy, "c"}},
        {%{running: "a", failed: nil, job: nil}, "b", {:deploy, "b"}}
      ]

      for {known, master, decision} <- cases,
          do: assert(Decision.decide(known, master) == decision)
    end

    test "tries a commit again only when it ran out of time, after 10 minutes, at most three times (conductor#783)" do
      for kind <- [:failed, :out_of_time], tries <- 1..4, waited <- [0, 599, 600, 6_000] do
        failed = %{commit: "b", kind: kind, tries: tries, waited: waited}
        again? = kind == :out_of_time and tries < 3 and waited >= 600

        assert Decision.decide(%{running: "a", failed: failed, job: nil}, "b") ==
                 if(again?, do: {:deploy, "b"}, else: :skip)

        # A newer commit never waits for the tries of an older one.
        assert Decision.decide(%{running: "a", failed: failed, job: nil}, "c") == {:deploy, "c"}
      end
    end
  end

  describe "the work" do
    test "the app starts the StateKeeper, Oban and the Pollers under the work, never beside it" do
      ids =
        for {id, _pid, _type, _modules} <- Supervisor.which_children(Conductor.Supervisor), do: id

      assert Conductor.WorkSupervisor in ids
      refute Conductor.Runtime.StateKeeper in ids
      refute Oban in ids
      refute Conductor.Runtime.Poller in ids

      work =
        for {id, _pid, _type, _modules} <- Supervisor.which_children(Conductor.WorkSupervisor),
            do: id

      assert Conductor.Runtime.StateKeeper in work
      assert Oban in work
    end

    test "a copy starts no work and no Deploy until it holds the lock", %{tmp_dir: tmp} do
      world = DeployWorld.home(tmp)
      DeployWorld.configure(world, "green")
      blue = DeployWorld.hold_lock(world, "blue", world.a)
      test = self()
      work = [%{id: :work, start: {Agent, :start_link, [fn -> send(test, :work_started) end]}}]

      start_supervised!(
        Deploy.Supervisor.child_spec(work: work, stop: &send(test, {:stopped, &1}))
      )

      refute_receive :work_started, 200
      assert DeployWorld.lock_status() == :waiting
      assert DynamicSupervisor.which_children(:conductor_deploy_work) == []
      refute_received :work_started

      :ok = Conductor.Adapters.Shell.unlock(blue)
      DeployWorld.eventually(fn -> DeployWorld.lock_status() == :holding end, "no lock")
      assert_received :work_started
    end

    test "no copy takes no lock and deploys nothing: its work is the work of the app, as it is" do
      assert Copy.current() == nil
      work = [%{id: :work, start: {Agent, :start_link, [fn -> :ok end]}}]

      assert %{id: Conductor.WorkSupervisor, start: {Supervisor, :start_link, [^work, _opts]}} =
               Deploy.Supervisor.child_spec(work: work, stop: &System.stop/1)
    end
  end

  describe "the one database" do
    test "DATABASE_PATH sets the database of a copy in dev, and CONDUCTOR_COPY and CONDUCTOR_STANDBY the copy" do
      config =
        StartCommand.config(%{
          "DATABASE_PATH" => "/home/u/conductor/conductor.db",
          "CONDUCTOR_COPY" => "green",
          "CONDUCTOR_STANDBY" => "abc"
        })

      assert config[Conductor.Runtime.Storage.Repo][:database] == "/home/u/conductor/conductor.db"
      assert config[Deploy][:copy] == "green"
      assert config[Deploy][:standby] == "abc"
    end

    test "with no DATABASE_PATH, dev keeps the database of the clone, and is no copy" do
      config = StartCommand.config(%{})
      assert config[Conductor.Runtime.Storage.Repo][:database] =~ "conductor_dev.db"
      assert config[Deploy][:copy] == nil
    end

    test "a standby builds a release of MIX_ENV=prod, migrates with it, and starts it (conductor#188)" do
      deploy = Reader.read!("config/config.exs", env: :prod)[:conductor][Deploy]

      assert deploy[:build] == [
               ~w(mix deps.get --only prod),
               ~w(mix compile),
               ~w(mix assets.deploy),
               ~w(mix docs),
               ~w(mix release --overwrite)
             ]

      assert deploy[:migrate] == [
               "_build/prod/rel/conductor/bin/conductor",
               "eval",
               "Conductor.Release.migrate()"
             ]

      assert deploy[:server] == ~w(_build/prod/rel/conductor/bin/conductor start)
      assert deploy[:ports] == %{"blue" => 4011, "green" => 4012}
    end

    test "the steps of a Deploy: the checkout with its commit, the build, then the migration" do
      steps =
        Decision.steps("abc", [["git", "checkout", :commit]], [~w(mix release)], ~w(bin/c eval m))

      assert steps == [
               {"checkout", ~w(git checkout abc)},
               {"build", ~w(mix release)},
               {"migrate", ~w(bin/c eval m)}
             ]
    end

    # conductor#488: a migration, such as the one that drops burn_downs, reaches the one database only from the release
    # that the build of the same Deploy makes. So the standby never migrates with code that is not built.
    test "in prod, a Deploy runs the build, then the migration from the release that the build made" do
      deploy = Reader.read!("config/config.exs", env: :prod)[:conductor][Deploy]
      steps = Decision.steps("abc", deploy[:checkout], deploy[:build], deploy[:migrate])
      names = Enum.dedup(for {name, _command} <- steps, do: name)
      [{"migrate", [program | _args]} | [{"build", release} | _]] = Enum.reverse(steps)

      assert names == ["checkout", "build", "migrate"]
      assert release == ~w(mix release --overwrite)
      assert program == "_build/prod/rel/conductor/bin/conductor"
    end

    test "in prod, CONDUCTOR_COPY and CONDUCTOR_STANDBY set the copy, as in dev" do
      config =
        StartCommand.config(
          %{
            "CONDUCTOR_COPY" => "green",
            "CONDUCTOR_STANDBY" => "abc",
            "DATABASE_PATH" => "/home/u/conductor/conductor.db",
            "SECRET_KEY_BASE" => String.duplicate("k", 64),
            "PORT" => "4012",
            "ENGINEER_FOLDER" => "/home/u/conductor-engineers",
            "GITEA_TOKEN" => "read-x",
            "CONDUCTOR_OWNER" => "ada",
            "GITEA_URL" => "http://git.example:3000",
            "GITEA_ORG" => "acme",
            "GITEA_PROJECT" => "Board",
            "ENGINEER_REPO_BASE" => "ssh://git@git.example/acme"
          },
          :prod
        )

      assert config[Deploy][:copy] == "green"
      assert config[Deploy][:standby] == "abc"
      assert config[Conductor.Runtime.Storage.Repo][:database] == "/home/u/conductor/conductor.db"
    end
  end

  describe "the tokens across a Deploy (conductor#311)" do
    test "the standby gets no secret of the tokens, and a token from before the Deploy works after it",
         %{tmp_dir: tmp} do
      world = DeployWorld.home(tmp)
      DeployWorld.configure(world, "blue")
      token = Tokens.tech_lead()
      b = DeployWorld.commit(world, "b.txt")

      {:ok, pid} = Standby.start("green", b, fn -> false end)
      assert Standby.smoke("green", b, pid, fn -> false end) == :ok
      Shell.stop(pid)

      # The stand-in server writes the token secret that it got: none. Both copies load the Endpoint's one key.
      assert File.read!(Path.join(world.home, "green.secret")) == ""
      assert Tokens.verify(token) == {:ok, {:tech_lead, "dendral-tech-lead"}}
    end
  end
end
