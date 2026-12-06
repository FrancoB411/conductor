defmodule Conductor.Start.Boot do
  @moduledoc """
  The start at boot (conductor#215, conductor#293, guides/architecture/ui-and-operations.md, section 4 step 7). Each
  `make start` copies the systemd user unit of the run copy, `priv/systemd/conductor.service`, to
  `~/.config/systemd/user/conductor.service`, reloads the user's systemd and enables the unit (`at_start/2`). At each
  boot, systemd runs the unit, which runs `make start` in the run copy. So no person installs the unit, and a change of
  the unit reaches the workstation at the next `make start`.

  The unit starts at boot only when the user's systemd starts at boot with no login: lingering. When lingering is off,
  `make start` prints the one step that needs root, `sudo loginctl enable-linger <user>`. It runs no sudo.

  The developer turns the boot start off with `make boot-off` (`off/2`): it writes the marker `~/conductor/boot-off`,
  disables the unit and deletes it. While the marker is there, `make start` installs no unit and says so.
  `make boot-on` (`on/2`) deletes the marker and installs the unit again.

  Each function takes the env of the start (`HOME`, and `USER` for the lingering) and the tools: `systemctl` runs
  `systemctl --user`, and `loginctl` runs `loginctl`, each `(args) -> {output, exit code}`. `tools/0` gives the real
  ones, and a test gives stand-ins, so no test changes the systemd of the machine. Each function gives the lines to say,
  with no prefix: a machine with no systemd gets a warning, and the start goes on.

  **Bound:** one file, `~/.config/systemd/user/conductor.service`, of about 2 KB, the link of `systemctl enable`, and
  the empty marker `~/conductor/boot-off`, after any number of starts (guides/architecture/capacity.md).

  **Remover:** none needed: each start writes the same unit file new, `off/2` deletes it, and `on/2` deletes the marker.
  """

  @unit "conductor.service"

  @typedoc "Runs a program with the arguments: `{output, exit code}`."
  @type command :: ([String.t()] -> {String.t(), non_neg_integer()})

  @typedoc "The `systemctl --user` and the `loginctl` that the boot start runs."
  @type tools :: %{systemctl: command(), loginctl: command()}

  @doc """
  The boot start of each `make start`: with no marker, it installs and enables the unit, then checks the lingering of
  `USER`. It gives the lines to say: none when the boot start works.
  """
  @spec at_start(map(), tools()) :: [String.t()]
  def at_start(env, tools) do
    if File.exists?(marker(env)) do
      [
        "Conductor does not start at boot: the boot start is off (#{marker(env)}). make boot-on turns it on."
      ]
    else
      case install(env["HOME"], tools.systemctl) do
        :ok -> linger(env["USER"], tools.loginctl)
        {:error, why} -> ["warning: Conductor does not start at boot: " <> why]
      end
    end
  end

  @doc """
  `make boot-on`: deletes the marker, then installs the unit as each start does. It gives the lines to say.
  """
  @spec on(map(), tools()) :: [String.t()]
  # The home comes from HOME of the developer on the workstation, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  def on(env, tools) do
    File.rm(marker(env))

    case at_start(env, tools) do
      [] -> ["Conductor starts at boot."]
      lines -> lines
    end
  end

  @doc """
  `make boot-off`: writes the marker first, so the boot start stays off also when systemd fails, then disables the unit,
  deletes it and reloads the user's systemd. It gives the lines to say.
  """
  @spec off(map(), tools()) :: [String.t()]
  # sobelow_skip ["Traversal.FileModule"]
  def off(env, tools) do
    marker = marker(env)
    File.mkdir_p!(Path.dirname(marker))
    File.write!(marker, "")
    file = unit_path(env["HOME"])

    result =
      if File.exists?(file) do
        with :ok <- run(tools.systemctl, ["disable", @unit]),
             :ok <- File.rm!(file),
             do: run(tools.systemctl, ["daemon-reload"])
      else
        :ok
      end

    off = "Conductor does not start at boot, also after make start. make boot-on turns it on."

    case result do
      :ok -> [off]
      {:error, why} -> ["warning: " <> why, off]
    end
  end

  # Installs and enables the unit for the user whose home is `home`: `:ok`, or `{:error, reason}` that names the step
  # that failed.
  # The home comes from HOME of make start on the workstation, never from a Card or a user.
  # sobelow_skip ["Traversal.FileModule"]
  defp install(home, systemctl) do
    file = unit_path(home)

    with :ok <- File.mkdir_p(Path.dirname(file)),
         :ok <- File.cp(unit_file(), file),
         :ok <- run(systemctl, ["daemon-reload"]) do
      run(systemctl, ["enable", @unit])
    else
      {:error, reason} when is_atom(reason) ->
        {:error, "#{file} was not written: #{:file.format_error(reason)}"}

      error ->
        error
    end
  end

  # The step that needs root, when the user's systemd does not start at boot with no login.
  defp linger(user, loginctl) do
    case loginctl.(["show-user", user || "", "--property=Linger", "--value"]) do
      {out, 0} ->
        if String.trim(out) == "yes",
          do: [],
          else: [
            "warning: Conductor starts at boot only when the user's systemd starts at boot with no login, and " <>
              "lingering is off for #{user}. Run the step that needs root once: sudo loginctl enable-linger #{user}"
          ]

      {out, code} ->
        [
          "warning: loginctl show-user #{user} exited #{code}: #{String.trim(out)}. Lingering was not checked."
        ]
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
  The real `systemctl --user` and `loginctl`, or ones that fail when the machine has no systemd. The arguments are fixed
  strings of this module and the user's name, never text of a Card. The tests replace them, so none changes the systemd
  of the machine.
  """
  @spec tools() :: tools()
  # coveralls-ignore-start
  def tools, do: %{systemctl: command("systemctl", ["--user"]), loginctl: command("loginctl", [])}

  defp command(name, prefix), do: command(name, System.find_executable(name), prefix)

  defp command(name, nil, _prefix), do: fn _args -> {"no #{name} on PATH", 127} end
  # sobelow_skip ["CI.System"]
  defp command(_name, program, prefix),
    do: &System.cmd(program, prefix ++ &1, stderr_to_stdout: true)

  # coveralls-ignore-stop

  defp unit_path(home), do: Path.join(home, ".config/systemd/user/" <> @unit)

  # The marker of make boot-off, in the Conductor home.
  defp marker(env), do: Path.join(env["HOME"], "conductor/boot-off")

  # The unit file of this copy of Conductor.
  defp unit_file, do: Application.app_dir(:conductor, Path.join("priv/systemd", @unit))
end
