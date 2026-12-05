defmodule Conductor.Start.Boot do
  @moduledoc """
  The start at boot (conductor#215, guides/architecture/ui-and-operations.md, section 4 step 7). Each `make start`
  copies the systemd user unit of the run copy, `priv/systemd/conductor.service`, to
  `~/.config/systemd/user/conductor.service`, reloads the user's systemd and enables the unit. At each boot, systemd
  runs the unit, which runs `make start` in the run copy. Lingering, which the workstation has on for Conductor's
  user, starts the user's systemd at boot with no login. So no person installs the unit, and a change of the unit
  reaches the workstation at the next `make start`.

  `systemctl` is an argument of `install/2`: `mix conductor.start` gives it `systemctl/0`, and a test gives a stand-in,
  so no test changes the systemd of the machine. A machine with no systemd (CI, a container) gets an error, and the
  start goes on: Conductor runs, and does not start at boot.

  **Bound:** one file, `~/.config/systemd/user/conductor.service`, of about 2 KB, and the link of `systemctl enable`,
  after any number of starts (guides/architecture/capacity.md).

  **Remover:** none needed: each start writes the same file new.
  """

  @unit "conductor.service"

  @typedoc "Runs `systemctl --user` with the arguments: `{output, exit code}`."
  @type systemctl :: ([String.t()] -> {String.t(), non_neg_integer()})

  @doc """
  Installs and enables the unit for the user whose home is `home`: `:ok`, or `{:error, reason}` that names the step
  that failed.
  """
  @spec install(Path.t(), systemctl()) :: :ok | {:error, String.t()}
  # The home comes from HOME of make start on the workstation, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  def install(home, systemctl) do
    dir = Path.join(home, ".config/systemd/user")

    with :ok <- File.mkdir_p(dir),
         :ok <- File.cp(unit_file(), Path.join(dir, @unit)),
         :ok <- run(systemctl, ["daemon-reload"]) do
      run(systemctl, ["enable", @unit])
    else
      {:error, reason} when is_atom(reason) ->
        {:error, "#{Path.join(dir, @unit)} was not written: #{:file.format_error(reason)}"}

      error ->
        error
    end
  end

  defp run(systemctl, args) do
    case systemctl.(args) do
      {_out, 0} ->
        :ok

      {out, code} ->
        {:error, "systemctl --user #{Enum.join(args, " ")} exited #{code}: #{String.trim(out)}"}
    end
  end

  @doc """
  The real `systemctl --user`, or one that fails when the machine has no systemd. The arguments are fixed strings of
  this module, never text of a Card or a user. The tests replace it, so none changes the systemd of the machine.
  """
  @spec systemctl() :: systemctl()
  # coveralls-ignore-start
  def systemctl, do: systemctl(System.find_executable("systemctl"))

  defp systemctl(nil), do: fn _args -> {"no systemctl on PATH", 127} end
  # sobelow_skip ["CI.System"]
  defp systemctl(program), do: &System.cmd(program, ["--user" | &1], stderr_to_stdout: true)
  # coveralls-ignore-stop

  # The unit file of this copy of Conductor.
  defp unit_file, do: Application.app_dir(:conductor, Path.join("priv/systemd", @unit))
end
