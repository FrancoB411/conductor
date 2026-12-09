defmodule Conductor.Adapters.Shell do
  @moduledoc """
  Connects Conductor to the operating system (guides/architecture/modules.md, section 7 item 3). Deploy is its first
  user: it reads master and the commit of a copy with `git`, runs the build steps of a copy, starts and stops a copy,
  and holds the lock file with `flock`. A caller does not know if a function runs Elixir code or a script of
  `priv/adapters/shell/`, so an Engineer can rewrite a script in Elixir and change no caller.

  Each program and its fixed arguments are strings of this module or of the app's config, never text of a Card or a
  user.

  **Bound:** the folder of each lock file (`lock/1`), mode 700, which `guard/1` makes once. Conductor has one lock
  file (`Conductor.Runtime.Deploy.Lock`), so one folder (guides/architecture/capacity.md).

  **Remover:** none needed: the folder stays for the next lock.
  """

  @typedoc """
  An environment: `{name, value}` pairs that a command gets on top of the environment of Conductor. A `nil` value
  unsets the name.
  """
  @type env :: [{String.t(), String.t() | nil}]

  # timeout exits 124 when the step runs too long, and 137 when it must kill the step.
  @late [124, 137]
  # flock exits with this code at once when another process holds the file.
  @held 75

  @doc "The newest commit of master on the remote `origin` of the git clone `dir`: `{:ok, sha}` or `{:error, why}`."
  @spec master(Path.t()) :: {:ok, String.t()} | {:error, String.t()}
  def master(dir) do
    with {:ok, out} <- git(dir, ~w(ls-remote --exit-code origin refs/heads/master)),
         [sha | _] <- String.split(out),
         do: {:ok, sha},
         else: (error -> error)
  end

  @doc "The commit that the git clone `dir` holds: `{:ok, sha}` or `{:error, why}`."
  @spec head(Path.t()) :: {:ok, String.t()} | {:error, String.t()}
  def head(dir) do
    with {:ok, out} <- git(dir, ~w(rev-parse HEAD)), do: {:ok, String.trim(out)}
  end

  @doc "Fetches each branch of the remote `origin` into the git clone `dir`: `:ok` or `{:error, why}` (conductor#390)."
  @spec fetch(Path.t()) :: :ok | {:error, String.t()}
  def fetch(dir) do
    with {:ok, _out} <- git(dir, ~w(fetch --quiet --prune origin)), do: :ok
  end

  @doc """
  Whether `commit` is an ancestor of `master` (or the same commit) in the git clone `dir`, by `git merge-base
  --is-ancestor` (conductor#390): `{:ok, true}`, `{:ok, false}`, or `{:error, why}` when git cannot tell, such as for
  a commit that the clone lacks.
  """
  @spec ancestor?(Path.t(), String.t(), String.t()) :: {:ok, boolean()} | {:error, String.t()}
  # The folder comes from the caller's option, and the commits from the Git host, never from a Card.
  # sobelow_skip ["CI.System"]
  def ancestor?(dir, commit, master) do
    args = ["-C", dir, "merge-base", "--is-ancestor", commit, master]

    # git exits 1 when the commit is not an ancestor, and another code when it cannot tell.
    case System.cmd("git", args, stderr_to_stdout: true) do
      {_out, 0} -> {:ok, true}
      {_out, 1} -> {:ok, false}
      {out, code} -> {:error, "git merge-base #{commit} exited #{code}: #{String.trim(out)}"}
    end
  end

  # The folder comes from the app's config, never from a Card or a user.
  # sobelow_skip ["CI.System"]
  defp git(dir, args) do
    case System.cmd("git", ["-C", dir | args], stderr_to_stdout: true) do
      {out, 0} ->
        {:ok, out}

      # The error text names no credential of a remote URL (`https://user:token@host/...`).
      {out, code} ->
        out = Regex.replace(~r{://[^/\s@]+@}, String.trim(out), "://")
        {:error, "git #{Enum.join(args, " ")} in #{dir} exited #{code}: #{out}"}
    end
  end

  @doc """
  Runs the command `argv` in the folder `dir` with `env`, for `secs` seconds at most: `{:ok, output}`,
  `{:error, :late, output}` when it took longer, or `{:error, exit_code, output}`.
  """
  @spec run([String.t()], Path.t(), env(), pos_integer()) ::
          {:ok, String.t()} | {:error, :late | integer(), String.t()}
  # sobelow_skip ["CI.System"]
  def run(argv, dir, env, secs) do
    case System.cmd("timeout", ["-k", "5", "#{secs}s" | argv],
           cd: dir,
           env: env,
           stderr_to_stdout: true
         ) do
      {out, 0} -> {:ok, out}
      {out, code} when code in @late -> {:error, :late, out}
      {out, code} -> {:error, code, out}
    end
  end

  @doc """
  Starts the command `argv` in the folder `dir` with `env`, in a session of its own, so it outlives this copy of
  Conductor. Its output goes to the end of the file `log`. Gives `{:ok, os_pid}`. The script always prints the process
  id, so a script that fails crashes the caller.
  """
  @spec start([String.t()], Path.t(), env(), Path.t()) :: {:ok, pos_integer()}
  # sobelow_skip ["CI.System"]
  def start(argv, dir, env, log) do
    opts = [cd: dir, env: env, stderr_to_stdout: true]
    {out, 0} = System.cmd(script("start-copy.sh"), [log | argv], opts)
    {:ok, String.to_integer(String.trim(out))}
  end

  @doc "Stops the process group that `os_pid` leads: TERM, and KILL when it still runs after 5 s."
  @spec stop(pos_integer()) :: :ok
  # sobelow_skip ["CI.System"]
  def stop(os_pid) do
    {_out, 0} =
      System.cmd(script("stop-group.sh"), [Integer.to_string(os_pid)], stderr_to_stdout: true)

    :ok
  end

  @doc "True when the process `os_pid` runs and is no zombie (an ended process whose parent has not read its exit)."
  @spec alive?(pos_integer()) :: boolean()
  # The path is /proc of an integer process id, never text of a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  def alive?(os_pid) do
    case File.read("/proc/#{os_pid}/stat") do
      {:ok, stat} -> not String.contains?(stat, ") Z ")
      {:error, _} -> false
    end
  end

  @doc """
  Takes the lock file `file` with `flock`, when no other process holds it: `{:ok, holder}`, `{:error, :held}`, or
  `{:error, why}`. The lock lasts while the caller's process lives and holds `holder` open; the kernel frees it when
  the process exits. The caller gets `{holder, {:exit_status, code}}` when `flock` ends while it holds the lock.

  Before it takes the file, it makes its folder with mode 700 and refuses a folder that other users may open, so only
  Conductor's own system user can hold the lock.
  """
  @spec lock(Path.t()) :: {:ok, port()} | {:error, :held | String.t()}
  def lock(file) do
    with :ok <- guard(Path.dirname(file)) do
      holder =
        Port.open({:spawn_executable, System.find_executable("flock")}, [
          :binary,
          :exit_status,
          args: ["-n", "-E", "#{@held}", file, "-c", "echo held; exec cat"]
        ])

      # flock answers at once: it holds the file and prints, or it exits.
      receive do
        {^holder, {:data, "held" <> _}} -> {:ok, holder}
        {^holder, {:exit_status, @held}} -> {:error, :held}
        {^holder, {:exit_status, code}} -> {:error, "flock of #{file} exited #{code}"}
      end
    end
  end

  @doc """
  True when another process holds the lock file `file` with `flock`. It holds the file for an instant when no process
  does, as `scripts/start.sh` checks it; a missing file is free.
  """
  @spec held?(Path.t()) :: boolean()
  def held?(file) do
    File.exists?(file) and
      match?({_out, @held}, System.cmd("flock", ["-n", "-E", "#{@held}", file, "true"]))
  end

  @doc "Lets go of the lock file that `lock/1` holds: the kernel frees it when its `flock` process ends."
  @spec unlock(port()) :: :ok
  def unlock(holder) do
    Port.close(holder)
    :ok
  end

  # The path comes from the app's config, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  defp guard(dir) do
    unless File.dir?(dir) do
      File.mkdir_p!(dir)
      File.chmod!(dir, 0o700)
    end

    %{mode: mode, uid: uid} = File.stat!(dir)

    cond do
      # /proc/self belongs to the user that Conductor runs as.
      uid != File.stat!("/proc/self").uid ->
        {:error,
         "the lock folder #{dir} belongs to the uid #{uid}, not to Conductor's own system user"}

      Bitwise.band(mode, 0o077) != 0 ->
        {:error,
         "the lock folder #{dir} has mode #{Integer.to_string(Bitwise.band(mode, 0o777), 8)}, not 700"}

      true ->
        :ok
    end
  end

  defp script(name), do: Application.app_dir(:conductor, Path.join("priv/adapters/shell", name))
end
