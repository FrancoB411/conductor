defmodule Conductor.DeployWorld do
  @moduledoc """
  A Deploy home in a temporary folder, for the tests of conductor#40: the remote of master (a bare repo with commit
  A), the clone `repo`, and the worktrees `blue` and `green` at commit A, as the start command makes them. It
  points `config :conductor, Conductor.Runtime.Deploy` at the home, and puts the old config back when the test ends.
  The stand-ins of config/test.exs build, migrate and start a copy (test/fixtures/shell/deploy/).
  """

  # Its own top-level boundary: only the tests of conductor#40 call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters, Conductor.Core, Conductor.Runtime],
    exports: []

  import ExUnit.Callbacks, only: [on_exit: 1]

  alias Conductor.Adapters.Shell
  alias Conductor.Core.Facts.Clock
  alias Conductor.Core.Facts.DeployFailed
  alias Conductor.Core.Facts.MasterCI
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.StateKeeper

  @doc """
  A new Deploy home in `tmp`: `%{home, origin, work, a}`, with `a` the commit of master.
  """
  def home(tmp) do
    origin = Path.join(tmp, "origin.git")
    work = Path.join(tmp, "work")
    home = Path.join(tmp, "conductor")
    git!(tmp, ["init", "--quiet", "--bare", "--initial-branch=master", origin])
    git!(tmp, ["clone", "--quiet", origin, work])
    ctx = %{home: home, origin: origin, work: work}
    a = commit(ctx, "README.md")
    git!(tmp, ["clone", "--quiet", origin, Path.join(home, "repo")])

    for copy <- ~w(blue green),
        do:
          git!(home, [
            "-C",
            "repo",
            "worktree",
            "add",
            "--quiet",
            "--detach",
            Path.join(home, copy),
            a
          ])

    on_exit(fn -> for copy <- ~w(blue green), do: stop_copy(home, copy) end)

    Map.put(ctx, :a, a)
  end

  @doc """
  Pushes a new commit to master that adds the file `name`, or each file of a list, and gives its sha. The CI of the
  commit gives `ci`, green by default (conductor#777), and Deploy takes only a green commit.
  """
  def commit(ctx, names, ci \\ "success") do
    names = List.wrap(names)
    for name <- names, do: File.write!(Path.join(ctx.work, name), "#{name}\n")
    git!(ctx.work, ["add" | names])

    git!(
      ctx.work,
      ~w(-c user.name=t -c user.email=t@t commit --quiet -m) ++ [Enum.join(names, " ")]
    )

    git!(ctx.work, ~w(push --quiet origin master))
    sha = String.trim(git!(ctx.work, ~w(rev-parse HEAD)))
    :ok = ci(ctx, sha, ci)
    sha
  end

  @doc """
  The CI of the commit `sha` of master gives `ci`, such as "success", as the MasterCI Sensor reads it (conductor#777).
  """
  def ci(ctx, sha, ci) do
    known = Map.new(StateKeeper.master_commits("conductor"), &{&1.sha, &1.ci})
    known = Map.put(known, sha, ci)
    shas = git!(ctx.work, ~w(rev-list --first-parent origin/master)) |> String.split()

    commits =
      for sha <- shas, do: %{sha: sha, ci: Map.get(known, sha, "success"), failed: [], card: nil}

    :ok = StateKeeper.update(%MasterCI{repo: "conductor", master_commits: commits})
  end

  @doc "Pushes a new commit to master that deletes the file `name`, or each file of a list, and gives its sha."
  def remove(ctx, names) do
    names = List.wrap(names)
    git!(ctx.work, ["rm", "--quiet" | names])

    git!(
      ctx.work,
      ~w(-c user.name=t -c user.email=t@t commit --quiet -m) ++
        ["remove #{Enum.join(names, " ")}"]
    )

    git!(ctx.work, ~w(push --quiet origin master))
    sha = String.trim(git!(ctx.work, ~w(rev-parse HEAD)))
    :ok = ci(ctx, sha, "success")
    sha
  end

  @doc "Puts `commit` in the worktree of `copy`, as a Deploy does."
  def check_out(ctx, copy, commit) do
    dir = Path.join(ctx.home, copy)
    git!(dir, ~w(fetch --quiet origin master))
    git!(dir, ~w(checkout --quiet --force --detach) ++ [commit])
  end

  @doc """
  Makes this Conductor the copy `copy` of the home of `ctx`, with the settings `more`, for this test only. When the
  test ends, the StateKeeper of the tests forgets the failed Deploy that the check handed it (conductor#213).
  """
  def configure(ctx, copy, more \\ []) do
    old = Application.fetch_env!(:conductor, Deploy)

    on_exit(fn ->
      Application.put_env(:conductor, Deploy, old)

      if Process.whereis(StateKeeper) do
        StateKeeper.update(%DeployFailed{})
        StateKeeper.update(%MasterCI{repo: "conductor", master_commits: []})
      end
    end)

    Application.put_env(
      :conductor,
      Deploy,
      Keyword.merge(old, Keyword.merge([home: ctx.home, copy: copy], more))
    )
  end

  @doc """
  Makes this Conductor the copy `copy` of the home of `ctx`, booted as a release whose script set the env vars
  `release` (conductor#374): it sets them in the OS env, and reads `config/runtime.exs` as the boot does. When the test
  ends, it puts back the old env vars and config.
  """
  def boot_release(ctx, copy, release) do
    {unset, set} = release |> Map.keys() |> Enum.split_with(&(System.get_env(&1) == nil))
    old = Map.new(set, &{&1, System.get_env(&1)})

    on_exit(fn ->
      System.put_env(old)
      Enum.each(unset, &System.delete_env/1)
    end)

    System.put_env(release)
    booted = Config.Reader.read!("config/runtime.exs", env: :test)[:conductor][Deploy]
    configure(ctx, copy, release_env: booted[:release_env])
  end

  @doc "Holds the lock file of the home of `ctx` in the test process, as a copy `copy` at `commit` does."
  def hold_lock(%{home: home}, copy, commit) do
    file = Path.join(home, "lock/conductor.lock")
    {:ok, holder} = Shell.lock(file)
    File.write!(file, "#{copy} #{commit}\n")
    holder
  end

  @doc "The status of the named Lock: `:testing`, `:waiting`, `:holding`, `:failed` or `:released`."
  def lock_status, do: :sys.get_state(Conductor.Runtime.Deploy.Lock).status

  @doc "The line of the lock file of the home: the copy that holds the lock, and its commit."
  def lock_line(%{home: home}),
    do: home |> Path.join("lock/conductor.lock") |> File.read!() |> String.trim()

  @doc "True when a process holds the lock file of the home."
  def held?(%{home: home}) do
    {_out, code} = System.cmd("flock", ["-n", Path.join(home, "lock/conductor.lock"), "true"])
    code != 0
  end

  @doc """
  The process id of the stand-in copy `copy` that a Deploy started, or nil. The shell creates the pid file before it
  writes the number, so a file with no full line yet gives nil too.
  """
  def copy_pid(home, copy) do
    with {:ok, text} <- File.read(Path.join(home, "#{copy}.pid")),
         {pid, "\n"} <- Integer.parse(text) do
      pid
    else
      _ -> nil
    end
  end

  defp stop_copy(home, copy) do
    if pid = copy_pid(home, copy), do: Shell.stop(pid)
  end

  @doc """
  Moves the time of the StateKeeper 10 minutes on, with a Clock Fact (conductor#783). The test sent the first Clock Fact
  (`Conductor.Test.APIRequests.clock_fact/1`) inside its sandbox.
  """
  def pass_ten_minutes do
    :ok = StateKeeper.update_time(%Clock{now: DateTime.from_unix!(StateKeeper.now() + 600)})
    # The StateKeeper writes the Stops after its reply, so none runs after the sandbox ends.
    _state = :sys.get_state(StateKeeper)
    :ok
  end

  @doc "Waits at most 20 s until `fun` gives a true value, on the shared wait; fails the test with `why` after."
  def eventually(fun, why) do
    check = fn -> if fun.(), do: :ok, else: {:error, why} end
    :ok = Conductor.Runtime.Poller.wait_until(check, every: 20, limit: 20_000)
  end

  defp git!(dir, args) do
    {out, 0} = System.cmd("git", args, cd: dir, stderr_to_stdout: true)
    out
  end
end
