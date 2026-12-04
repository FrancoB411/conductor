defmodule Conductor.DeployWorld do
  @moduledoc """
  A Deploy home in a temporary folder, for the tests of conductor#40: the remote of master (a bare repo with commit
  A), the clone `repo`, the worktrees `blue` and `green` at commit A, as the start command makes them, and the one
  database of both copies, `<home>/conductor.db`, which a Repo of its own opens outside the sandbox of the tests. It
  points `config :conductor, Conductor.Runtime.Deploy` at the home, so a copy that takes the lock migrates that
  database (conductor#109) with the migrations that a test gives, and puts the old config back when the test ends. The stand-ins of config/test.exs build
  and start a copy (test/fixtures/shell/deploy/).
  """

  # Its own top-level boundary: only the tests of conductor#40 call it.
  use Conductor.Boundaries.Declare,
    top_level?: true,
    deps: [{Conductor, :compile}, Conductor.Adapters, Conductor.Runtime],
    exports: []

  import ExUnit.Callbacks, only: [on_exit: 1, start_supervised!: 1]

  alias Conductor.Adapters.Shell
  alias Conductor.Runtime.Deploy
  alias Conductor.Runtime.Storage.Repo

  @doc """
  A new Deploy home in `tmp`: `%{home, origin, work, a, db}`, with `a` the commit of master and `db` the Repo of the
  database of the home.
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

    db =
      start_supervised!(
        {Repo,
         name: nil,
         database: Path.join(home, "conductor.db"),
         pool: DBConnection.ConnectionPool,
         pool_size: 1}
      )

    Map.merge(ctx, %{a: a, db: db})
  end

  @doc "Pushes a new commit to master that adds the file `name`, and gives its sha."
  def commit(ctx, name) do
    File.write!(Path.join(ctx.work, name), "#{name}\n")
    git!(ctx.work, ["add", name])
    git!(ctx.work, ~w(-c user.name=t -c user.email=t@t commit --quiet -m) ++ [name])
    git!(ctx.work, ~w(push --quiet origin master))
    String.trim(git!(ctx.work, ~w(rev-parse HEAD)))
  end

  @doc "Puts `commit` in the worktree of `copy`, as a Deploy does."
  def check_out(ctx, copy, commit) do
    dir = Path.join(ctx.home, copy)
    git!(dir, ~w(fetch --quiet origin master))
    git!(dir, ~w(checkout --quiet --force --detach) ++ [commit])
  end

  @doc """
  Makes this Conductor the copy `copy` of the home of `ctx`, with the settings `more`, for this test only. A copy that
  takes the lock runs the migrations of `more` on the database of the home, or none.
  """
  def configure(ctx, copy, more \\ []) do
    old = Application.fetch_env!(:conductor, Deploy)
    on_exit(fn -> Application.put_env(:conductor, Deploy, old) end)

    migrate =
      if db = ctx[:db], do: [migrate: [migrations: [], dynamic_repo: db, log: false]], else: []

    Application.put_env(
      :conductor,
      Deploy,
      Keyword.merge(old, Keyword.merge([home: ctx.home, copy: copy] ++ migrate, more))
    )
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

  @doc "The process id of the stand-in copy `copy` that a Deploy started, or nil."
  def copy_pid(home, copy) do
    case File.read(Path.join(home, "#{copy}.pid")) do
      {:ok, text} -> String.to_integer(String.trim(text))
      {:error, :enoent} -> nil
    end
  end

  defp stop_copy(home, copy) do
    if pid = copy_pid(home, copy), do: Shell.stop(pid)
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
